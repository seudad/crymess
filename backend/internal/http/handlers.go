package http

import (
	"context"
	"net/http"
	"strconv"

	"messenger-backend/internal/auth"
	"messenger-backend/internal/domain"
	"messenger-backend/internal/ws"

	"github.com/gin-gonic/gin"
)

type Handlers struct {
	Auth     *auth.Service
	Users    *domain.UserRepository
	Dialogs  *domain.DialogRepository
	Messages *domain.MessageRepository
	Hub      *ws.Hub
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
	UserID  int64  `json:"user_id"`
	IsGroup bool   `json:"is_group"`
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
	Ciphertext string `json:"ciphertext" binding:"required"`
	Nonce      string `json:"nonce"`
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
		items = append(items, messageJSON(&m))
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

	msg, err := h.Messages.Create(c.Request.Context(), dialogID, uid, in.Ciphertext, in.Nonce)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "send_failed"})
		return
	}

	// Broadcast via WebSocket to all dialog participants
	go h.broadcastMessage(dialogID, msg, uid)

	c.JSON(http.StatusCreated, messageJSON(msg))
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
	payload := ws.NewMessageEvent(msg.ID, msg.DialogID, msg.SenderID, msg.Ciphertext, msg.Nonce, msg.SentAt)
	h.Hub.BroadcastNewMessage(uids, payload)
}

// --- JSON helpers ---

func userJSON(u *domain.User) gin.H {
	return gin.H{
		"id":           u.ID,
		"username":     u.Username,
		"display_name": u.DisplayName,
		"avatar_url":   u.AvatarURL,
	}
}

func dialogJSON(d *domain.DialogWithMeta) gin.H {
	parts := make([]gin.H, 0, len(d.Participants))
	for _, p := range d.Participants {
		parts = append(parts, gin.H{
			"user_id":  p.UserID,
			"username": p.Username,
			"role":     p.Role,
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
	return gin.H{
		"id":         m.ID,
		"dialog_id":  m.DialogID,
		"sender_id":  m.SenderID,
		"ciphertext": m.Ciphertext,
		"nonce":      m.Nonce,
		"sent_at":    m.SentAt,
	}
}
