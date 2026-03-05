package domain

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type CallHistory struct {
	ID          int64
	DialogID    int64
	CallerID    int64
	CalleeID    int64
	CallType    string // "voice" or "video"
	Status      string // "missed", "declined", "completed"
	StartedAt   time.Time
	EndedAt     *time.Time
	DurationSec int
}

type CallRepository struct {
	db *pgxpool.Pool
}

func NewCallRepository(db *pgxpool.Pool) *CallRepository {
	return &CallRepository{db: db}
}

func (r *CallRepository) Create(ctx context.Context, dialogID, callerID, calleeID int64, callType string) (*CallHistory, error) {
	var c CallHistory
	err := r.db.QueryRow(ctx,
		`INSERT INTO call_history (dialog_id, caller_id, callee_id, call_type, status)
		 VALUES ($1, $2, $3, $4, 'missed')
		 RETURNING id, dialog_id, caller_id, callee_id, call_type, status, started_at, ended_at, duration_sec`,
		dialogID, callerID, calleeID, callType,
	).Scan(&c.ID, &c.DialogID, &c.CallerID, &c.CalleeID, &c.CallType, &c.Status, &c.StartedAt, &c.EndedAt, &c.DurationSec)
	return &c, err
}

func (r *CallRepository) UpdateStatus(ctx context.Context, id int64, status string) error {
	_, err := r.db.Exec(ctx,
		`UPDATE call_history SET status = $2 WHERE id = $1`,
		id, status)
	return err
}

func (r *CallRepository) EndCall(ctx context.Context, id int64, status string) error {
	_, err := r.db.Exec(ctx,
		`UPDATE call_history 
		 SET status = $2, ended_at = NOW(), 
		     duration_sec = EXTRACT(EPOCH FROM (NOW() - started_at))::INT
		 WHERE id = $1`,
		id, status)
	return err
}

func (r *CallRepository) GetByID(ctx context.Context, id int64) (*CallHistory, error) {
	var c CallHistory
	err := r.db.QueryRow(ctx,
		`SELECT id, dialog_id, caller_id, callee_id, call_type, status, started_at, ended_at, duration_sec
		 FROM call_history WHERE id = $1`, id,
	).Scan(&c.ID, &c.DialogID, &c.CallerID, &c.CalleeID, &c.CallType, &c.Status, &c.StartedAt, &c.EndedAt, &c.DurationSec)
	return &c, err
}

func (r *CallRepository) ListByDialog(ctx context.Context, dialogID int64, limit int) ([]CallHistory, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx,
		`SELECT id, dialog_id, caller_id, callee_id, call_type, status, started_at, ended_at, duration_sec
		 FROM call_history WHERE dialog_id = $1 ORDER BY started_at DESC LIMIT $2`,
		dialogID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var calls []CallHistory
	for rows.Next() {
		var c CallHistory
		if err := rows.Scan(&c.ID, &c.DialogID, &c.CallerID, &c.CalleeID, &c.CallType, &c.Status, &c.StartedAt, &c.EndedAt, &c.DurationSec); err != nil {
			return nil, err
		}
		calls = append(calls, c)
	}
	return calls, nil
}

func (r *CallRepository) ListByUser(ctx context.Context, userID int64, limit int) ([]CallHistory, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx,
		`SELECT id, dialog_id, caller_id, callee_id, call_type, status, started_at, ended_at, duration_sec
		 FROM call_history WHERE caller_id = $1 OR callee_id = $1 ORDER BY started_at DESC LIMIT $2`,
		userID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var calls []CallHistory
	for rows.Next() {
		var c CallHistory
		if err := rows.Scan(&c.ID, &c.DialogID, &c.CallerID, &c.CalleeID, &c.CallType, &c.Status, &c.StartedAt, &c.EndedAt, &c.DurationSec); err != nil {
			return nil, err
		}
		calls = append(calls, c)
	}
	return calls, nil
}

func (r *CallRepository) GetActiveCall(ctx context.Context, dialogID int64) (*CallHistory, error) {
	var c CallHistory
	err := r.db.QueryRow(ctx,
		`SELECT id, dialog_id, caller_id, callee_id, call_type, status, started_at, ended_at, duration_sec
		 FROM call_history 
		 WHERE dialog_id = $1 AND status = 'missed' AND ended_at IS NULL
		 ORDER BY started_at DESC LIMIT 1`, dialogID,
	).Scan(&c.ID, &c.DialogID, &c.CallerID, &c.CalleeID, &c.CallType, &c.Status, &c.StartedAt, &c.EndedAt, &c.DurationSec)
	if err != nil {
		return nil, err
	}
	return &c, nil
}
