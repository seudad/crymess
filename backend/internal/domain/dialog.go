package domain

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type Dialog struct {
	ID        int64
	IsGroup   bool
	CreatedBy int64
	CreatedAt time.Time
	UpdatedAt time.Time
}

type DialogWithMeta struct {
	Dialog
	Participants []DialogParticipant
	LastMessage  *Message
}

type DialogParticipant struct {
	DialogID  int64
	UserID    int64
	Username  string
	Role      string
	AvatarURL *string
	JoinedAt  time.Time
}

type DialogRepository struct {
	db *pgxpool.Pool
}

func NewDialogRepository(db *pgxpool.Pool) *DialogRepository {
	return &DialogRepository{db: db}
}

func (r *DialogRepository) Create(ctx context.Context, createdBy int64, isGroup bool, participantIDs []int64) (*Dialog, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	var d Dialog
	err = tx.QueryRow(ctx,
		`INSERT INTO dialogs (is_group, created_by) VALUES ($1, $2)
		 RETURNING id, is_group, created_by, created_at, updated_at`,
		isGroup, createdBy,
	).Scan(&d.ID, &d.IsGroup, &d.CreatedBy, &d.CreatedAt, &d.UpdatedAt)
	if err != nil {
		return nil, err
	}

	allIDs := append([]int64{createdBy}, participantIDs...)
	for _, uid := range allIDs {
		role := "member"
		if uid == createdBy {
			role = "owner"
		}
		_, err = tx.Exec(ctx,
			`INSERT INTO dialog_participants (dialog_id, user_id, role) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
			d.ID, uid, role,
		)
		if err != nil {
			return nil, err
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return &d, nil
}

func (r *DialogRepository) ListByUser(ctx context.Context, userID int64) ([]DialogWithMeta, error) {
	const q = `
SELECT d.id, d.is_group, d.created_by, d.created_at, d.updated_at
FROM dialogs d
JOIN dialog_participants dp ON dp.dialog_id = d.id
WHERE dp.user_id = $1
ORDER BY d.updated_at DESC
`
	rows, err := r.db.Query(ctx, q, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var dialogs []DialogWithMeta
	for rows.Next() {
		var d Dialog
		if err := rows.Scan(&d.ID, &d.IsGroup, &d.CreatedBy, &d.CreatedAt, &d.UpdatedAt); err != nil {
			return nil, err
		}
		dialogs = append(dialogs, DialogWithMeta{Dialog: d})
	}

	for i := range dialogs {
		parts, err := r.getParticipants(ctx, dialogs[i].ID)
		if err != nil {
			return nil, err
		}
		dialogs[i].Participants = parts

		msg, err := r.lastMessage(ctx, dialogs[i].ID)
		if err == nil && msg != nil {
			dialogs[i].LastMessage = msg
		}
	}

	return dialogs, nil
}

func (r *DialogRepository) GetByID(ctx context.Context, dialogID int64) (*DialogWithMeta, error) {
	var d Dialog
	err := r.db.QueryRow(ctx,
		`SELECT id, is_group, created_by, created_at, updated_at FROM dialogs WHERE id = $1`, dialogID,
	).Scan(&d.ID, &d.IsGroup, &d.CreatedBy, &d.CreatedAt, &d.UpdatedAt)
	if err != nil {
		return nil, err
	}

	parts, err := r.getParticipants(ctx, d.ID)
	if err != nil {
		return nil, err
	}

	return &DialogWithMeta{Dialog: d, Participants: parts}, nil
}

func (r *DialogRepository) IsParticipant(ctx context.Context, dialogID, userID int64) (bool, error) {
	var exists bool
	err := r.db.QueryRow(ctx,
		`SELECT EXISTS(SELECT 1 FROM dialog_participants WHERE dialog_id=$1 AND user_id=$2)`,
		dialogID, userID,
	).Scan(&exists)
	return exists, err
}

func (r *DialogRepository) GetParticipantIDs(ctx context.Context, dialogID int64) ([]int64, error) {
	rows, err := r.db.Query(ctx,
		`SELECT user_id FROM dialog_participants WHERE dialog_id=$1`, dialogID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []int64
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, nil
}

func (r *DialogRepository) FindDirectDialog(ctx context.Context, userA, userB int64) (int64, error) {
	const q = `
SELECT d.id FROM dialogs d
JOIN dialog_participants a ON a.dialog_id = d.id AND a.user_id = $1
JOIN dialog_participants b ON b.dialog_id = d.id AND b.user_id = $2
WHERE d.is_group = FALSE
LIMIT 1
`
	var id int64
	err := r.db.QueryRow(ctx, q, userA, userB).Scan(&id)
	return id, err
}

func (r *DialogRepository) getParticipants(ctx context.Context, dialogID int64) ([]DialogParticipant, error) {
	rows, err := r.db.Query(ctx,
		`SELECT dp.dialog_id, dp.user_id, u.username, dp.role, u.avatar_url, dp.joined_at
		 FROM dialog_participants dp
		 JOIN users u ON u.id = dp.user_id
		 WHERE dp.dialog_id = $1`, dialogID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var parts []DialogParticipant
	for rows.Next() {
		var p DialogParticipant
		if err := rows.Scan(&p.DialogID, &p.UserID, &p.Username, &p.Role, &p.AvatarURL, &p.JoinedAt); err != nil {
			return nil, err
		}
		parts = append(parts, p)
	}
	return parts, nil
}

func (r *DialogRepository) lastMessage(ctx context.Context, dialogID int64) (*Message, error) {
	var m Message
	err := r.db.QueryRow(ctx,
		`SELECT id, dialog_id, sender_id, ciphertext, nonce, sent_at, delivered_at, read_at
		 FROM messages WHERE dialog_id=$1 ORDER BY sent_at DESC LIMIT 1`, dialogID,
	).Scan(&m.ID, &m.DialogID, &m.SenderID, &m.Ciphertext, &m.Nonce, &m.SentAt, &m.DeliveredAt, &m.ReadAt)
	if err != nil {
		return nil, err
	}
	return &m, nil
}
