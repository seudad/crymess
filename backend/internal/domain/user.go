package domain

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type User struct {
	ID           int64
	Username     string
	PasswordHash string
	DisplayName  *string
	AvatarURL    *string
	LastSeenAt   *time.Time
	IsOnline     bool
	CreatedAt    time.Time
	UpdatedAt    time.Time
}

type UserRepository struct {
	db *pgxpool.Pool
}

func NewUserRepository(db *pgxpool.Pool) *UserRepository {
	return &UserRepository{db: db}
}

func (r *UserRepository) Create(ctx context.Context, username, passwordHash string) (*User, error) {
	const q = `
INSERT INTO users (username, password_hash, display_name)
VALUES ($1, $2, $1)
RETURNING id, username, password_hash, display_name, avatar_url, last_seen_at, is_online, created_at, updated_at
`
	row := r.db.QueryRow(ctx, q, username, passwordHash)
	var u User
	if err := row.Scan(&u.ID, &u.Username, &u.PasswordHash, &u.DisplayName, &u.AvatarURL, &u.LastSeenAt, &u.IsOnline, &u.CreatedAt, &u.UpdatedAt); err != nil {
		return nil, err
	}
	return &u, nil
}

func (r *UserRepository) GetByUsername(ctx context.Context, username string) (*User, error) {
	const q = `
SELECT id, username, password_hash, display_name, avatar_url, last_seen_at, is_online, created_at, updated_at
FROM users WHERE username = $1
`
	row := r.db.QueryRow(ctx, q, username)
	var u User
	if err := row.Scan(&u.ID, &u.Username, &u.PasswordHash, &u.DisplayName, &u.AvatarURL, &u.LastSeenAt, &u.IsOnline, &u.CreatedAt, &u.UpdatedAt); err != nil {
		return nil, err
	}
	return &u, nil
}

func (r *UserRepository) GetByID(ctx context.Context, id int64) (*User, error) {
	const q = `
SELECT id, username, password_hash, display_name, avatar_url, last_seen_at, is_online, created_at, updated_at
FROM users WHERE id = $1
`
	row := r.db.QueryRow(ctx, q, id)
	var u User
	if err := row.Scan(&u.ID, &u.Username, &u.PasswordHash, &u.DisplayName, &u.AvatarURL, &u.LastSeenAt, &u.IsOnline, &u.CreatedAt, &u.UpdatedAt); err != nil {
		return nil, err
	}
	return &u, nil
}

func (r *UserRepository) UpdateProfile(ctx context.Context, id int64, displayName string) error {
	const q = `UPDATE users SET display_name = $2, updated_at = NOW() WHERE id = $1`
	_, err := r.db.Exec(ctx, q, id, displayName)
	return err
}

func (r *UserRepository) UpdateAvatar(ctx context.Context, id int64, avatarURL string) error {
	const q = `UPDATE users SET avatar_url = $2, updated_at = NOW() WHERE id = $1`
	_, err := r.db.Exec(ctx, q, id, avatarURL)
	return err
}

func (r *UserRepository) SearchByUsername(ctx context.Context, prefix string, limit int) ([]User, error) {
	const q = `
SELECT id, username, password_hash, display_name, avatar_url, last_seen_at, is_online, created_at, updated_at
FROM users WHERE username ILIKE $1 || '%' ORDER BY username LIMIT $2
`
	rows, err := r.db.Query(ctx, q, prefix, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var users []User
	for rows.Next() {
		var u User
		if err := rows.Scan(&u.ID, &u.Username, &u.PasswordHash, &u.DisplayName, &u.AvatarURL, &u.LastSeenAt, &u.IsOnline, &u.CreatedAt, &u.UpdatedAt); err != nil {
			return nil, err
		}
		users = append(users, u)
	}
	return users, nil
}

func (r *UserRepository) SetOnline(ctx context.Context, id int64, online bool) error {
	if online {
		_, err := r.db.Exec(ctx, `UPDATE users SET is_online = true, last_seen_at = NOW() WHERE id = $1`, id)
		return err
	}
	_, err := r.db.Exec(ctx, `UPDATE users SET is_online = false, last_seen_at = NOW() WHERE id = $1`, id)
	return err
}

func (r *UserRepository) GetOnlineStatus(ctx context.Context, ids []int64) (map[int64]bool, error) {
	result := make(map[int64]bool)
	if len(ids) == 0 {
		return result, nil
	}
	rows, err := r.db.Query(ctx, `SELECT id, is_online FROM users WHERE id = ANY($1)`, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		var online bool
		if err := rows.Scan(&id, &online); err != nil {
			return nil, err
		}
		result[id] = online
	}
	return result, nil
}
