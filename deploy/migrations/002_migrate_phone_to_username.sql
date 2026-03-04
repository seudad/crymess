-- Migration: phone auth -> username/password auth
-- Run this if you have existing DB with old schema (phone column)

DO $$
BEGIN
    -- Add username if missing
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'users' AND column_name = 'username'
    ) THEN
        ALTER TABLE users ADD COLUMN username VARCHAR(64);
        UPDATE users SET username = 'user_' || id WHERE username IS NULL;
        ALTER TABLE users ALTER COLUMN username SET NOT NULL;
        CREATE UNIQUE INDEX IF NOT EXISTS users_username_key ON users (username);
    END IF;

    -- Add password_hash if missing
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'users' AND column_name = 'password_hash'
    ) THEN
        ALTER TABLE users ADD COLUMN password_hash TEXT;
        -- Placeholder hash (bcrypt of "MIGRATE_CHANGE_ME") - migrated users must re-register
        UPDATE users SET password_hash = '$2a$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi'
            WHERE password_hash IS NULL;
        ALTER TABLE users ALTER COLUMN password_hash SET NOT NULL;
    END IF;

    -- Drop phone if exists
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'users' AND column_name = 'phone'
    ) THEN
        ALTER TABLE users DROP COLUMN phone;
    END IF;
END $$;
