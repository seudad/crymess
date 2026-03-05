-- Add online status to users
ALTER TABLE users ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;
ALTER TABLE users ADD COLUMN IF NOT EXISTS is_online BOOLEAN NOT NULL DEFAULT FALSE;

-- Create call history table
CREATE TABLE IF NOT EXISTS call_history (
    id              BIGSERIAL PRIMARY KEY,
    dialog_id       BIGINT NOT NULL REFERENCES dialogs(id) ON DELETE CASCADE,
    caller_id       BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    callee_id       BIGINT NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    call_type       VARCHAR(16) NOT NULL DEFAULT 'voice', -- 'voice' or 'video'
    status          VARCHAR(16) NOT NULL DEFAULT 'missed', -- 'missed', 'declined', 'completed'
    started_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ended_at        TIMESTAMPTZ,
    duration_sec    INT DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_call_history_dialog ON call_history (dialog_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_call_history_caller ON call_history (caller_id, started_at DESC);
CREATE INDEX IF NOT EXISTS idx_call_history_callee ON call_history (callee_id, started_at DESC);

-- Add message status tracking (delivered_at and read_at already exist in messages table)
-- We need to track who has read the message in group chats
CREATE TABLE IF NOT EXISTS message_read_status (
    message_id  BIGINT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
    user_id     BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    read_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_message_read_status_user ON message_read_status (user_id, read_at DESC);
