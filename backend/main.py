import sqlite3
from datetime import datetime
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import httpx
import feedparser

app = FastAPI(title="Personal Hub API", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

DB_FILE = "hub.db"


def get_db():
    conn = sqlite3.connect(DB_FILE)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    conn = get_db()
    try:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,          -- 'expense' or 'iou'
                title TEXT NOT NULL,
                amount REAL NOT NULL,
                category TEXT DEFAULT 'General',
                is_settled INTEGER DEFAULT 0,
                created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS notes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,          -- 'idea' or 'learning'
                title TEXT NOT NULL,
                content TEXT DEFAULT '',
                created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS reminders (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                due_date TEXT NOT NULL,
                is_done INTEGER DEFAULT 0,
                created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS roadmap_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                track TEXT NOT NULL,         -- 'AI' or 'Cybersecurity'
                topic TEXT NOT NULL,
                status TEXT DEFAULT 'To Learn'
            )
            """
        )

        # Pre-seed starter AI & Cybersecurity upskilling topics once
        existing = conn.execute("SELECT COUNT(*) FROM roadmap_items").fetchone()[0]
        if existing == 0:
            starter_topics = [
                ("Cybersecurity", "Networking Fundamentals (TCP/IP, DNS, HTTP)", "To Learn"),
                ("Cybersecurity", "Linux Command Line & Permissions", "To Learn"),
                ("Cybersecurity", "OWASP Top 10 Web & API Vulnerabilities", "To Learn"),
                ("Cybersecurity", "OWASP Mobile Security (MASVS)", "To Learn"),
                ("AI", "Python & FastAPI Backend Engineering", "Learning"),
                ("AI", "Prompt Engineering & Structured Outputs", "To Learn"),
                ("AI", "RAG (Search Over Your Own Notes)", "To Learn"),
                ("AI", "LLM Security & Prompt Injection Defense", "To Learn"),
            ]
            conn.executemany(
                "INSERT INTO roadmap_items (track, topic, status) VALUES (?, ?, ?)",
                starter_topics,
            )
        conn.commit()
    finally:
        conn.close()


init_db()


# ---------- Schemas ----------
class TransactionCreate(BaseModel):
    kind: str  # "expense" or "iou"
    title: str
    amount: float
    category: str = "General"


class NoteCreate(BaseModel):
    kind: str = "idea"  # "idea" or "learning"
    title: str
    content: str = ""


class ReminderCreate(BaseModel):
    title: str
    due_date: str


class RoadmapUpdate(BaseModel):
    status: str  # "To Learn", "Learning", "Mastered"


# ---------- Endpoints ----------
@app.get("/")
def health_check():
    return {"status": "ok", "message": "Personal Hub FastAPI is running!"}


@app.post("/transactions")
def create_transaction(item: TransactionCreate):
    if item.kind not in ("expense", "iou"):
        raise HTTPException(status_code=400, detail="kind must be 'expense' or 'iou'")
    conn = get_db()
    try:
        now = datetime.now().isoformat(timespec="seconds")
        cur = conn.execute(
            """
            INSERT INTO transactions (kind, title, amount, category, is_settled, created_at)
            VALUES (?, ?, ?, ?, 0, ?)
            """,
            (item.kind, item.title, item.amount, item.category, now),
        )
        conn.commit()
        return {"id": cur.lastrowid, "status": "saved"}
    finally:
        conn.close()


@app.get("/transactions")
def list_transactions():
    conn = get_db()
    try:
        rows = conn.execute("SELECT * FROM transactions ORDER BY id DESC").fetchall()
        items = [dict(r) for r in rows]
        total_expenses = sum(i["amount"] for i in items if i["kind"] == "expense")
        total_iou_pending = sum(
            i["amount"] for i in items if i["kind"] == "iou" and i["is_settled"] == 0
        )
        return {
            "total_expenses": total_expenses,
            "total_iou_pending": total_iou_pending,
            "items": items,
        }
    finally:
        conn.close()


@app.patch("/transactions/{tx_id}/settle")
def settle_iou(tx_id: int):
    conn = get_db()
    try:
        cur = conn.execute(
            "UPDATE transactions SET is_settled = 1 WHERE id = ? AND kind = 'iou'",
            (tx_id,),
        )
        conn.commit()
        if cur.rowcount == 0:
            raise HTTPException(status_code=404, detail="IOU not found")
        return {"status": "settled"}
    finally:
        conn.close()


@app.post("/notes")
def create_note(note: NoteCreate):
    if note.kind not in ("idea", "learning"):
        raise HTTPException(status_code=400, detail="kind must be 'idea' or 'learning'")
    conn = get_db()
    try:
        now = datetime.now().isoformat(timespec="seconds")
        cur = conn.execute(
            "INSERT INTO notes (kind, title, content, created_at) VALUES (?, ?, ?, ?)",
            (note.kind, note.title, note.content, now),
        )
        conn.commit()
        return {"id": cur.lastrowid, "status": "saved"}
    finally:
        conn.close()


@app.get("/notes")
def list_notes():
    conn = get_db()
    try:
        rows = conn.execute("SELECT * FROM notes ORDER BY id DESC").fetchall()
        return {"items": [dict(r) for r in rows]}
    finally:
        conn.close()


@app.post("/reminders")
def create_reminder(rem: ReminderCreate):
    conn = get_db()
    try:
        now = datetime.now().isoformat(timespec="seconds")
        cur = conn.execute(
            "INSERT INTO reminders (title, due_date, is_done, created_at) VALUES (?, ?, 0, ?)",
            (rem.title, rem.due_date, now),
        )
        conn.commit()
        return {"id": cur.lastrowid, "status": "saved"}
    finally:
        conn.close()


@app.get("/reminders")
def list_reminders():
    conn = get_db()
    try:
        rows = conn.execute("SELECT * FROM reminders ORDER BY is_done ASC, id DESC").fetchall()
        return {"items": [dict(r) for r in rows]}
    finally:
        conn.close()


@app.patch("/reminders/{rem_id}/toggle")
def toggle_reminder(rem_id: int):
    conn = get_db()
    try:
        cur = conn.execute(
            "UPDATE reminders SET is_done = CASE WHEN is_done = 1 THEN 0 ELSE 1 END WHERE id = ?",
            (rem_id,),
        )
        conn.commit()
        if cur.rowcount == 0:
            raise HTTPException(status_code=404, detail="Reminder not found")
        return {"status": "updated"}
    finally:
        conn.close()


@app.get("/roadmap")
def get_roadmap():
    conn = get_db()
    try:
        rows = conn.execute("SELECT * FROM roadmap_items ORDER BY track, id").fetchall()
        return {"items": [dict(r) for r in rows]}
    finally:
        conn.close()


@app.patch("/roadmap/{item_id}")
def update_roadmap(item_id: int, body: RoadmapUpdate):
    if body.status not in ("To Learn", "Learning", "Mastered"):
        raise HTTPException(status_code=400, detail="Invalid status")
    conn = get_db()
    try:
        cur = conn.execute(
            "UPDATE roadmap_items SET status = ? WHERE id = ?",
            (body.status, item_id),
        )
        conn.commit()
        if cur.rowcount == 0:
            raise HTTPException(status_code=404, detail="Topic not found")
        return {"status": "updated"}
    finally:
        conn.close()


@app.get("/cyber-news")
async def get_cyber_news():
    feeds = [
        ("The Hacker News", "https://feeds.feedburner.com/TheHackersNews"),
        ("BleepingComputer", "https://www.bleepingcomputer.com/feed/"),
        ("Krebs on Security", "https://krebsonsecurity.com/feed/"),
    ]
    articles = []
    async with httpx.AsyncClient(
        timeout=6.0,
        follow_redirects=True,
        headers={"User-Agent": "PersonalHubApp/1.0"},
    ) as client:
        for source, url in feeds:
            try:
                resp = await client.get(url)
                parsed = feedparser.parse(resp.text)
                for entry in parsed.entries[:5]:
                    articles.append(
                        {
                            "source": source,
                            "title": entry.get("title", "No Title"),
                            "link": entry.get("link", ""),
                            "published": entry.get("published", ""),
                        }
                    )
            except Exception:
                continue
    return {"items": articles}