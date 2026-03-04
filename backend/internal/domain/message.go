package domain

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type Message struct {
	ID          int64
	DialogID    int64
	SenderID    int64
	Ciphertext  string
	Nonce       string
	MessageType string
	FileID      *int64
	SentAt      time.Time
	DeliveredAt *time.Time
	ReadAt      *time.Time
}

type MessageRepository struct {
	db *pgxpool.Pool
}

func NewMessageRepository(db *pgxpool.Pool) *MessageRepository {
	return &MessageRepository{db: db}
}

func (r *MessageRepository) Create(ctx context.Context, dialogID, senderID int64, ciphertext, nonce, messageType string, fileID *int64) (*Message, error) {
	if messageType == "" {
		messageType = "text"
	}
	var m Message
	err := r.db.QueryRow(ctx,
		`INSERT INTO messages (dialog_id, sender_id, ciphertext, nonce, message_type, file_id)
		 VALUES ($1, $2, $3, $4, $5, $6)
		 RETURNING id, dialog_id, sender_id, ciphertext, nonce, message_type, file_id, sent_at, delivered_at, read_at`,
		dialogID, senderID, ciphertext, nonce, messageType, fileID,
	).Scan(&m.ID, &m.DialogID, &m.SenderID, &m.Ciphertext, &m.Nonce, &m.MessageType, &m.FileID, &m.SentAt, &m.DeliveredAt, &m.ReadAt)
	if err != nil {
		return nil, err
	}

	_, _ = r.db.Exec(ctx, `UPDATE dialogs SET updated_at = NOW() WHERE id = $1`, dialogID)
	return &m, nil
}

func (r *MessageRepository) ListByDialog(ctx context.Context, dialogID int64, beforeID int64, limit int) ([]Message, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}

	var q string
	var args []any
	if beforeID > 0 {
		q = `SELECT id, dialog_id, sender_id, ciphertext, nonce, message_type, file_id, sent_at, delivered_at, read_at
		     FROM messages WHERE dialog_id=$1 AND id < $2 ORDER BY id DESC LIMIT $3`
		args = []any{dialogID, beforeID, limit}
	} else {
		q = `SELECT id, dialog_id, sender_id, ciphertext, nonce, message_type, file_id, sent_at, delivered_at, read_at
		     FROM messages WHERE dialog_id=$1 ORDER BY id DESC LIMIT $2`
		args = []any{dialogID, limit}
	}

	rows, err := r.db.Query(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var msgs []Message
	for rows.Next() {
		var m Message
		if err := rows.Scan(&m.ID, &m.DialogID, &m.SenderID, &m.Ciphertext, &m.Nonce, &m.MessageType, &m.FileID, &m.SentAt, &m.DeliveredAt, &m.ReadAt); err != nil {
			return nil, err
		}
		msgs = append(msgs, m)
	}
	return msgs, nil
}
