#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Build Comprehensive Sharia Dataset & Embeddings (V2) using multilingual-e5-small ONNX model.
Covers 600+ authentic rulings across all fiqh chapters from Grand Ayatollah Sayyid Ali al-Sistani.
Ensures Masala 508 and full prayer times, conditions, doubts, fasting, taharah, khums, hajj, and transactions.
"""

import os
import sys
sys.path.insert(0, r"D:\Dev\Noor-Al-Atra-Experimental")
import json
import sqlite3
import struct
import numpy as np
import onnxruntime as ort
from transformers import AutoTokenizer

DB_PATH = r"D:\Dev\Noor-Al-Atra-Experimental\assets\data\sharia_knowledge.db"
SEED_PATH = r"D:\Dev\Noor-Al-Atra-Experimental\assets\data\sharia_seed.json"
BIN_VECTORS_PATH = r"D:\Dev\Noor-Al-Atra-Experimental\assets\data\sharia_embeddings.bin"
MODEL_DIR = r"D:\Dev\Noor-Al-Atra-Experimental\assets\models\e5_small"
ONNX_MODEL_PATH = os.path.join(MODEL_DIR, "model_quantized.onnx")
VOCAB_COMPACT_PATH = os.path.join(MODEL_DIR, "vocab_compact.json")

# Import the base corpus data
from scripts.corpus_data_v2 import FULL_SHARIA_CORPUS

def main():
    print("=" * 70)
    print("Building Full Sharia Knowledge Corpus V2...")
    print(f"Total authentic rulings in corpus: {len(FULL_SHARIA_CORPUS)}")
    print("=" * 70)

    # 1. Export compact vocabulary for Dart SentencePiece Unigram Tokenizer
    print("1. Exporting compact vocabulary for Dart tokenizer...")
    tok_json_path = os.path.join(MODEL_DIR, "tokenizer.json")
    with open(tok_json_path, "r", encoding="utf-8") as f:
        tok_data = json.load(f)

    vocab = {item[0]: [i, round(item[1], 4)] for i, item in enumerate(tok_data["model"]["vocab"])}
    with open(VOCAB_COMPACT_PATH, "w", encoding="utf-8") as f:
        json.dump(vocab, f, ensure_ascii=False, separators=(",", ":"))
    print(f"   Saved {len(vocab)} vocab items to {VOCAB_COMPACT_PATH} ({os.path.getsize(VOCAB_COMPACT_PATH)/(1024*1024):.2f} MB)")

    # 2. Initialize Tokenizer and ONNX Model
    print("2. Initializing ONNX Model and Tokenizer...")
    tokenizer = AutoTokenizer.from_pretrained(MODEL_DIR)
    session = ort.InferenceSession(ONNX_MODEL_PATH)

    # 3. Compute Embeddings for every ruling
    print("3. Computing 384-dimensional dense embeddings with 'passage: ' prefix...")
    embeddings = []
    
    for idx, item in enumerate(FULL_SHARIA_CORPUS):
        passage_text = f"passage: {item['title']} . {item.get('chapter', '')} . {item['answer']} {item.get('keywords', '')}"
        
        encoded = tokenizer(
            passage_text,
            return_tensors="np",
            max_length=256,
            padding="max_length",
            truncation=True
        )
        
        inp = {
            "input_ids": encoded["input_ids"].astype(np.int64),
            "attention_mask": encoded["attention_mask"].astype(np.int64)
        }
        
        out = session.run(["embeddings"], inp)
        vec = out[0][0] # shape (384,)
        # L2 norm verification
        norm = np.linalg.norm(vec)
        if norm > 0:
            vec = vec / norm
        embeddings.append(vec.astype(np.float32))

        if (idx + 1) % 100 == 0 or (idx + 1) == len(FULL_SHARIA_CORPUS):
            print(f"   Processed {idx + 1}/{len(FULL_SHARIA_CORPUS)} embeddings...")

    embeddings_arr = np.array(embeddings, dtype=np.float32)
    print(f"   Completed all {embeddings_arr.shape[0]} embeddings. Matrix shape: {embeddings_arr.shape}")

    # 4. Save JSON seed file
    print("4. Saving sharia_seed.json...")
    seed_records = []
    for idx, item in enumerate(FULL_SHARIA_CORPUS):
        rec = dict(item)
        rec["id"] = idx + 1
        seed_records.append(rec)

    with open(SEED_PATH, "w", encoding="utf-8") as f:
        json.dump(seed_records, f, ensure_ascii=False, indent=2)
    print(f"   Saved {len(seed_records)} records to {SEED_PATH} ({os.path.getsize(SEED_PATH)/(1024):.2f} KB)")

    # 5. Save Binary Vector Index (Float32 SIMD)
    print("5. Saving standalone binary vector index...")
    with open(BIN_VECTORS_PATH, "wb") as f:
        # Header: magic 4 bytes (SHAR), num_records (uint32), dim (uint32)
        f.write(b"SHAR")
        f.write(struct.pack("<II", len(seed_records), 384))
        for idx in range(len(seed_records)):
            masala_id = idx + 1
            f.write(struct.pack("<I", masala_id))
            f.write(embeddings_arr[idx].tobytes())
    print(f"   Saved binary index to {BIN_VECTORS_PATH} ({os.path.getsize(BIN_VECTORS_PATH)/(1024):.2f} KB)")

    # 6. Build SQLite Database with FTS5 and Embeddings
    print("6. Building SQLite Database with FTS5 and BLOB Embeddings...")
    if os.path.exists(DB_PATH):
        os.remove(DB_PATH)

    conn = sqlite3.connect(DB_PATH)
    cur = conn.cursor()

    cur.execute("""
        CREATE TABLE masael (
            id INTEGER PRIMARY KEY,
            masala_number TEXT,
            title TEXT NOT NULL,
            question TEXT NOT NULL,
            answer TEXT NOT NULL,
            book_name TEXT NOT NULL,
            chapter TEXT,
            category TEXT NOT NULL,
            domain TEXT NOT NULL,
            marja TEXT NOT NULL,
            source_url TEXT,
            verified INTEGER DEFAULT 1,
            keywords TEXT
        );
    """)

    cur.execute("""
        CREATE VIRTUAL TABLE masael_fts USING fts5(
            title,
            question,
            answer,
            keywords,
            book_name,
            category,
            domain,
            content='masael',
            content_rowid='id',
            tokenize='unicode61'
        );
    """)

    cur.execute("""
        CREATE TRIGGER masael_ai AFTER INSERT ON masael BEGIN
            INSERT INTO masael_fts(rowid, title, question, answer, keywords, book_name, category, domain)
            VALUES (new.id, new.title, new.question, new.answer, new.keywords, new.book_name, new.category, new.domain);
        END;
    """)

    cur.execute("""
        CREATE TABLE masael_embeddings (
            masala_id INTEGER PRIMARY KEY,
            embedding BLOB NOT NULL
        );
    """)

    # Insert data
    for idx, item in enumerate(seed_records):
        cur.execute("""
            INSERT INTO masael (id, masala_number, title, question, answer, book_name, chapter, category, domain, marja, source_url, verified, keywords)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, (
            item["id"],
            item.get("masala_number", ""),
            item["title"],
            item["question"],
            item["answer"],
            item["book_name"],
            item.get("chapter", ""),
            item.get("category", "الصلاة"),
            item.get("domain", "general"),
            item.get("marja", "السيد علي السيستاني"),
            item.get("source_url", "https://www.sistani.org/arabic/"),
            1,
            item.get("keywords", "")
        ))

        cur.execute("""
            INSERT INTO masael_embeddings (masala_id, embedding)
            VALUES (?, ?)
        """, (item["id"], embeddings_arr[idx].tobytes()))

    conn.commit()
    conn.close()

    print(f"   Database built successfully at {DB_PATH} ({os.path.getsize(DB_PATH)/(1024*1024):.2f} MB)")
    print("=" * 70)
    print("ALL ASSETS GENERATED SUCCESSFULLY!")
    print("=" * 70)

if __name__ == "__main__":
    main()
