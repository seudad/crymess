package http

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"messenger-backend/internal/auth"
	"messenger-backend/internal/domain"
	"messenger-backend/internal/ws"

	"github.com/gin-gonic/gin"
)

type Handlers struct {
	Auth       *auth.Service
	Users      *domain.UserRepository
	Dialogs    *domain.DialogRepository
	Messages   *domain.MessageRepository
	Files      *domain.FileRepository
	Calls      *domain.CallRepository
	Hub        *ws.Hub
	UploadPath string
}

// --- Auth ---

type registerInput struct {
	Username string `json:"username" binding:"required"`
	Password string `json:"password" binding:"required"`
}

func (h *Handlers) Register(c *gin.Context) {
	var in registerInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}

	user, tokens, err := h.Auth.Register(c.Request.Context(), in.Username, in.Password)
	if err != nil {
		status := http.StatusInternalServerError
		switch err.Error() {
		case "invalid_username", "password_too_short":
			status = http.StatusBadRequest
		case "username_taken":
			status = http.StatusConflict
		}
		c.JSON(status, gin.H{"error": err.Error()})
		return
	}

	c.JSON(http.StatusCreated, gin.H{
		"access_token":  tokens.AccessToken,
		"refresh_token": tokens.RefreshToken,
		"user":          userJSON(user),
	})
}

type loginInput struct {
	Username string `json:"username" binding:"required"`
	Password string `json:"password" binding:"required"`
}

func (h *Handlers) Login(c *gin.Context) {
	var in loginInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}

	user, tokens, err := h.Auth.Login(c.Request.Context(), in.Username, in.Password)
	if err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": err.Error()})
		return
	}

	c.JSON(http.StatusOK, gin.H{
		"access_token":  tokens.AccessToken,
		"refresh_token": tokens.RefreshToken,
		"user":          userJSON(user),
	})
}

type refreshInput struct {
	RefreshToken string `json:"refresh_token" binding:"required"`
}

func (h *Handlers) Refresh(c *gin.Context) {
	var in refreshInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}
	t, err := h.Auth.Refresh(c.Request.Context(), in.RefreshToken)
	if err != nil {
		c.JSON(http.StatusUnauthorized, gin.H{"error": err.Error()})
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"access_token":  t.AccessToken,
		"refresh_token": t.RefreshToken,
	})
}

type logoutInput struct {
	RefreshToken string `json:"refresh_token"`
}

func (h *Handlers) Logout(c *gin.Context) {
	accessToken, _ := c.Get("access_token")
	at, _ := accessToken.(string)
	var in logoutInput
	_ = c.ShouldBindJSON(&in)
	_ = h.Auth.Logout(c.Request.Context(), at, in.RefreshToken)
	c.JSON(http.StatusOK, gin.H{"status": "ok"})
}

// --- Me ---

func (h *Handlers) GetMe(c *gin.Context) {
	uid := c.GetInt64("user_id")
	u, err := h.Users.GetByID(c.Request.Context(), uid)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "user_not_found"})
		return
	}
	c.JSON(http.StatusOK, userJSON(u))
}

type updateMeInput struct {
	DisplayName string `json:"display_name"`
}

func (h *Handlers) UpdateMe(c *gin.Context) {
	uid := c.GetInt64("user_id")
	var in updateMeInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}
	if err := h.Users.UpdateProfile(c.Request.Context(), uid, in.DisplayName); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "update_failed"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"status": "ok"})
}

func (h *Handlers) UploadAvatar(c *gin.Context) {
	uid := c.GetInt64("user_id")

	file, header, err := c.Request.FormFile("avatar")
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "no_file"})
		return
	}
	defer file.Close()

	if header.Size > 5*1024*1024 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "file_too_large"})
		return
	}

	ext := filepath.Ext(header.Filename)
	if ext == "" {
		ext = ".jpg"
	}
	filename := fmt.Sprintf("avatar_%d_%s%s", uid, randomString(8), ext)
	storagePath := filepath.Join(h.UploadPath, "avatars", filename)

	if err := os.MkdirAll(filepath.Dir(storagePath), 0755); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}

	dst, err := os.Create(storagePath)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}
	defer dst.Close()

	if _, err := io.Copy(dst, file); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}

	avatarURL := "/uploads/avatars/" + filename
	if err := h.Users.UpdateAvatar(c.Request.Context(), uid, avatarURL); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "update_failed"})
		return
	}

	c.JSON(http.StatusOK, gin.H{"avatar_url": avatarURL})
}

// --- Users search ---

func (h *Handlers) SearchUsers(c *gin.Context) {
	q := c.Query("q")
	if len(q) < 2 {
		c.JSON(http.StatusOK, gin.H{"items": []any{}})
		return
	}
	users, err := h.Users.SearchByUsername(c.Request.Context(), q, 20)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "search_failed"})
		return
	}
	items := make([]gin.H, 0, len(users))
	for _, u := range users {
		items = append(items, userJSON(&u))
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

// --- Dialogs ---

type createDialogInput struct {
	UserID  int64 `json:"user_id"`
	IsGroup bool  `json:"is_group"`
}

func (h *Handlers) ListDialogs(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogs, err := h.Dialogs.ListByUser(c.Request.Context(), uid)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "list_failed"})
		return
	}
	items := make([]gin.H, 0, len(dialogs))
	for _, d := range dialogs {
		items = append(items, dialogJSON(&d))
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

func (h *Handlers) CreateDialog(c *gin.Context) {
	uid := c.GetInt64("user_id")
	var in createDialogInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}

	if !in.IsGroup && in.UserID > 0 {
		existingID, err := h.Dialogs.FindDirectDialog(c.Request.Context(), uid, in.UserID)
		if err == nil && existingID > 0 {
			c.JSON(http.StatusOK, gin.H{"id": existingID, "existing": true})
			return
		}
	}

	var participants []int64
	if in.UserID > 0 && in.UserID != uid {
		participants = []int64{in.UserID}
	}

	d, err := h.Dialogs.Create(c.Request.Context(), uid, in.IsGroup, participants)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "create_failed"})
		return
	}
	c.JSON(http.StatusCreated, gin.H{"id": d.ID})
}

func (h *Handlers) GetDialog(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	d, err := h.Dialogs.GetByID(c.Request.Context(), dialogID)
	if err != nil {
		c.JSON(http.StatusNotFound, gin.H{"error": "not_found"})
		return
	}
	c.JSON(http.StatusOK, dialogJSON(d))
}

// --- Messages ---

type sendMessageInput struct {
	Ciphertext  string `json:"ciphertext" binding:"required"`
	Nonce       string `json:"nonce"`
	MessageType string `json:"message_type"`
	FileID      *int64 `json:"file_id"`
}

func (h *Handlers) ListMessages(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	beforeID, _ := strconv.ParseInt(c.Query("before"), 10, 64)
	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "50"))

	msgs, err := h.Messages.ListByDialog(c.Request.Context(), dialogID, beforeID, limit)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "list_failed"})
		return
	}

	items := make([]gin.H, 0, len(msgs))
	for _, m := range msgs {
		items = append(items, h.messageJSONWithFile(c.Request.Context(), &m))
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

func (h *Handlers) SendMessage(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	var in sendMessageInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}

	msgType := in.MessageType
	if msgType == "" {
		msgType = "text"
	}

	msg, err := h.Messages.Create(c.Request.Context(), dialogID, uid, in.Ciphertext, in.Nonce, msgType, in.FileID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "send_failed"})
		return
	}

	go h.broadcastMessage(dialogID, msg, uid)

	c.JSON(http.StatusCreated, h.messageJSONWithFile(c.Request.Context(), msg))
}

// --- File Upload ---

func (h *Handlers) UploadFile(c *gin.Context) {
	uid := c.GetInt64("user_id")

	file, header, err := c.Request.FormFile("file")
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "no_file"})
		return
	}
	defer file.Close()

	if header.Size > 50*1024*1024 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "file_too_large"})
		return
	}

	ext := filepath.Ext(header.Filename)
	filename := fmt.Sprintf("%d_%s%s", uid, randomString(16), ext)

	mimeType := header.Header.Get("Content-Type")
	if mimeType == "" {
		mimeType = "application/octet-stream"
	}

	subdir := "files"
	if strings.HasPrefix(mimeType, "image/") {
		subdir = "images"
	} else if strings.HasPrefix(mimeType, "video/") {
		subdir = "videos"
	} else if strings.HasPrefix(mimeType, "audio/") {
		subdir = "audio"
	}

	storagePath := filepath.Join(h.UploadPath, subdir, filename)

	if err := os.MkdirAll(filepath.Dir(storagePath), 0755); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}

	dst, err := os.Create(storagePath)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}
	defer dst.Close()

	if _, err := io.Copy(dst, file); err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "storage_error"})
		return
	}

	f, err := h.Files.Create(c.Request.Context(), uid, filename, header.Filename, mimeType, header.Size, storagePath)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "db_error"})
		return
	}

	c.JSON(http.StatusCreated, gin.H{
		"id":            f.ID,
		"filename":      f.Filename,
		"original_name": f.OriginalName,
		"mime_type":     f.MimeType,
		"size":          f.SizeBytes,
		"url":           "/uploads/" + subdir + "/" + filename,
	})
}

func (h *Handlers) GetFile(c *gin.Context) {
	filename := c.Param("filename")
	subdir := c.Param("subdir")

	if subdir == "" {
		subdir = "files"
	}

	filePath := filepath.Join(h.UploadPath, subdir, filename)

	if _, err := os.Stat(filePath); os.IsNotExist(err) {
		c.JSON(http.StatusNotFound, gin.H{"error": "not_found"})
		return
	}

	c.File(filePath)
}

func (h *Handlers) broadcastMessage(dialogID int64, msg *domain.Message, senderID int64) {
	participantIDs, err := h.Dialogs.GetParticipantIDs(context.Background(), dialogID)
	if err != nil {
		return
	}
	uids := make([]uint64, 0, len(participantIDs))
	for _, id := range participantIDs {
		uids = append(uids, uint64(id))
	}
	payload := ws.NewMessageEvent(msg.ID, msg.DialogID, msg.SenderID, msg.Ciphertext, msg.Nonce, msg.MessageType, msg.FileID, msg.SentAt)
	h.Hub.BroadcastNewMessage(uids, payload)
}

// --- JSON helpers ---

func userJSON(u *domain.User) gin.H {
	result := gin.H{
		"id":           u.ID,
		"username":     u.Username,
		"display_name": u.DisplayName,
		"avatar_url":   u.AvatarURL,
		"is_online":    u.IsOnline,
	}
	if u.LastSeenAt != nil {
		result["last_seen_at"] = u.LastSeenAt
	}
	return result
}

func dialogJSON(d *domain.DialogWithMeta) gin.H {
	parts := make([]gin.H, 0, len(d.Participants))
	for _, p := range d.Participants {
		parts = append(parts, gin.H{
			"user_id":    p.UserID,
			"username":   p.Username,
			"role":       p.Role,
			"avatar_url": p.AvatarURL,
		})
	}
	result := gin.H{
		"id":           d.ID,
		"is_group":     d.IsGroup,
		"created_by":   d.CreatedBy,
		"participants": parts,
		"created_at":   d.CreatedAt,
		"updated_at":   d.UpdatedAt,
	}
	if d.LastMessage != nil {
		result["last_message"] = messageJSON(d.LastMessage)
	}
	return result
}

func messageJSON(m *domain.Message) gin.H {
	result := gin.H{
		"id":           m.ID,
		"dialog_id":    m.DialogID,
		"sender_id":    m.SenderID,
		"ciphertext":   m.Ciphertext,
		"nonce":        m.Nonce,
		"message_type": m.MessageType,
		"sent_at":      m.SentAt,
	}
	if m.FileID != nil {
		result["file_id"] = *m.FileID
	}
	if m.DeliveredAt != nil {
		result["delivered_at"] = m.DeliveredAt
	}
	if m.ReadAt != nil {
		result["read_at"] = m.ReadAt
	}
	return result
}

func (h *Handlers) messageJSONWithFile(ctx context.Context, m *domain.Message) gin.H {
	result := messageJSON(m)
	if m.FileID != nil {
		f, err := h.Files.GetByID(ctx, *m.FileID)
		if err == nil {
			subdir := "files"
			if strings.HasPrefix(f.MimeType, "image/") {
				subdir = "images"
			} else if strings.HasPrefix(f.MimeType, "video/") {
				subdir = "videos"
			} else if strings.HasPrefix(f.MimeType, "audio/") {
				subdir = "audio"
			}
			result["file"] = gin.H{
				"id":            f.ID,
				"filename":      f.Filename,
				"original_name": f.OriginalName,
				"mime_type":     f.MimeType,
				"size":          f.SizeBytes,
				"url":           "/uploads/" + subdir + "/" + f.Filename,
			}
		}
	}
	return result
}

func randomString(n int) string {
	b := make([]byte, n)
	rand.Read(b)
	return hex.EncodeToString(b)[:n]
}

// --- Message Status ---

type markReadInput struct {
	UpToMessageID int64 `json:"up_to_message_id" binding:"required"`
}

func (h *Handlers) MarkMessagesRead(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	var in markReadInput
	if err := c.ShouldBindJSON(&in); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_payload"})
		return
	}

	readIDs, err := h.Messages.MarkRead(c.Request.Context(), dialogID, uid, in.UpToMessageID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "mark_read_failed"})
		return
	}

	if len(readIDs) > 0 {
		go h.broadcastMessageStatus(dialogID, readIDs, "read", uid)
	}

	c.JSON(http.StatusOK, gin.H{"marked_count": len(readIDs)})
}

func (h *Handlers) MarkMessagesDelivered(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	deliveredIDs, err := h.Messages.MarkDelivered(c.Request.Context(), dialogID, uid)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "mark_delivered_failed"})
		return
	}

	if len(deliveredIDs) > 0 {
		go h.broadcastMessageStatus(dialogID, deliveredIDs, "delivered", uid)
	}

	c.JSON(http.StatusOK, gin.H{"marked_count": len(deliveredIDs)})
}

func (h *Handlers) broadcastMessageStatus(dialogID int64, messageIDs []int64, status string, byUserID int64) {
	participantIDs, err := h.Dialogs.GetParticipantIDs(context.Background(), dialogID)
	if err != nil {
		return
	}
	uids := make([]uint64, 0, len(participantIDs))
	for _, id := range participantIDs {
		uids = append(uids, uint64(id))
	}
	payload := ws.NewMessageStatusEvent(messageIDs, dialogID, status, byUserID)
	h.Hub.BroadcastNewMessage(uids, payload)
}

// --- Call History ---

func (h *Handlers) ListCallHistory(c *gin.Context) {
	uid := c.GetInt64("user_id")
	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "50"))

	calls, err := h.Calls.ListByUser(c.Request.Context(), uid, limit)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "list_failed"})
		return
	}

	items := make([]gin.H, 0, len(calls))
	for _, call := range calls {
		items = append(items, callJSON(&call))
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

func (h *Handlers) ListDialogCalls(c *gin.Context) {
	uid := c.GetInt64("user_id")
	dialogID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	ok, _ := h.Dialogs.IsParticipant(c.Request.Context(), dialogID, uid)
	if !ok {
		c.JSON(http.StatusForbidden, gin.H{"error": "not_participant"})
		return
	}

	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "50"))
	calls, err := h.Calls.ListByDialog(c.Request.Context(), dialogID, limit)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "list_failed"})
		return
	}

	items := make([]gin.H, 0, len(calls))
	for _, call := range calls {
		items = append(items, callJSON(&call))
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

func callJSON(c *domain.CallHistory) gin.H {
	result := gin.H{
		"id":           c.ID,
		"dialog_id":    c.DialogID,
		"caller_id":    c.CallerID,
		"callee_id":    c.CalleeID,
		"call_type":    c.CallType,
		"status":       c.Status,
		"started_at":   c.StartedAt,
		"duration_sec": c.DurationSec,
	}
	if c.EndedAt != nil {
		result["ended_at"] = c.EndedAt
	}
	return result
}

// --- Online Status ---

func (h *Handlers) GetUserOnlineStatus(c *gin.Context) {
	userID, err := strconv.ParseInt(c.Param("id"), 10, 64)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_id"})
		return
	}

	u, err := h.Users.GetByID(c.Request.Context(), userID)
	if err != nil {
		c.JSON(http.StatusNotFound, gin.H{"error": "user_not_found"})
		return
	}

	result := gin.H{
		"user_id":   u.ID,
		"is_online": u.IsOnline,
	}
	if u.LastSeenAt != nil {
		result["last_seen_at"] = u.LastSeenAt
	}
	c.JSON(http.StatusOK, result)
}
