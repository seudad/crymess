package domain

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type File struct {
	ID           int64
	UserID       int64
	Filename     string
	OriginalName string
	MimeType     string
	SizeBytes    int64
	StoragePath  string
	CreatedAt    time.Time
}

type FileRepository struct {
	db *pgxpool.Pool
}

func NewFileRepository(db *pgxpool.Pool) *FileRepository {
	return &FileRepository{db: db}
}

func (r *FileRepository) Create(ctx context.Context, userID int64, filename, originalName, mimeType string, sizeBytes int64, storagePath string) (*File, error) {
	var f File
	err := r.db.QueryRow(ctx,
		`INSERT INTO files (user_id, filename, original_name, mime_type, size_bytes, storage_path)
		 VALUES ($1, $2, $3, $4, $5, $6)
		 RETURNING id, user_id, filename, original_name, mime_type, size_bytes, storage_path, created_at`,
		userID, filename, originalName, mimeType, sizeBytes, storagePath,
	).Scan(&f.ID, &f.UserID, &f.Filename, &f.OriginalName, &f.MimeType, &f.SizeBytes, &f.StoragePath, &f.CreatedAt)
	if err != nil {
		return nil, err
	}
	return &f, nil
}

func (r *FileRepository) GetByID(ctx context.Context, id int64) (*File, error) {
	var f File
	err := r.db.QueryRow(ctx,
		`SELECT id, user_id, filename, original_name, mime_type, size_bytes, storage_path, created_at
		 FROM files WHERE id = $1`, id,
	).Scan(&f.ID, &f.UserID, &f.Filename, &f.OriginalName, &f.MimeType, &f.SizeBytes, &f.StoragePath, &f.CreatedAt)
	if err != nil {
		return nil, err
	}
	return &f, nil
}

func (r *FileRepository) GetByFilename(ctx context.Context, filename string) (*File, error) {
	var f File
	err := r.db.QueryRow(ctx,
		`SELECT id, user_id, filename, original_name, mime_type, size_bytes, storage_path, created_at
		 FROM files WHERE filename = $1`, filename,
	).Scan(&f.ID, &f.UserID, &f.Filename, &f.OriginalName, &f.MimeType, &f.SizeBytes, &f.StoragePath, &f.CreatedAt)
	if err != nil {
		return nil, err
	}
	return &f, nil
}
