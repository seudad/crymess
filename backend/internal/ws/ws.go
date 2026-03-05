package ws

import (
	"encoding/json"
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/gorilla/websocket"
)

type OnlineCallback func(userID int64, online bool)

type Hub struct {
	mu             sync.RWMutex
	conns          map[uint64]map[*websocket.Conn]struct{}
	onlineCallback OnlineCallback
}

func NewHub() *Hub {
	return &Hub{
		conns: make(map[uint64]map[*websocket.Conn]struct{}),
	}
}

func (h *Hub) SetOnlineCallback(cb OnlineCallback) {
	h.onlineCallback = cb
}

func (h *Hub) IsOnline(userID uint64) bool {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.conns[userID]) > 0
}

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
}

type WSEvent struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data"`
}

type NewMessageData struct {
	ID          int64     `json:"id"`
	DialogID    int64     `json:"dialog_id"`
	SenderID    int64     `json:"sender_id"`
	Ciphertext  string    `json:"ciphertext"`
	Nonce       string    `json:"nonce"`
	MessageType string    `json:"message_type"`
	FileID      *int64    `json:"file_id,omitempty"`
	SentAt      time.Time `json:"sent_at"`
}

type TypingData struct {
	DialogID int64  `json:"dialog_id"`
	UserID   int64  `json:"user_id"`
	Username string `json:"username"`
}

func NewMessageEvent(id, dialogID, senderID int64, ciphertext, nonce, messageType string, fileID *int64, sentAt time.Time) []byte {
	data, _ := json.Marshal(NewMessageData{
		ID:          id,
		DialogID:    dialogID,
		SenderID:    senderID,
		Ciphertext:  ciphertext,
		Nonce:       nonce,
		MessageType: messageType,
		FileID:      fileID,
		SentAt:      sentAt,
	})
	evt, _ := json.Marshal(WSEvent{Type: "message_new", Data: data})
	return evt
}

func NewTypingEvent(dialogID, userID int64, username string) []byte {
	data, _ := json.Marshal(TypingData{
		DialogID: dialogID,
		UserID:   userID,
		Username: username,
	})
	evt, _ := json.Marshal(WSEvent{Type: "typing", Data: data})
	return evt
}

type OnlineStatusData struct {
	UserID   int64 `json:"user_id"`
	IsOnline bool  `json:"is_online"`
}

func NewOnlineStatusEvent(userID int64, online bool) []byte {
	data, _ := json.Marshal(OnlineStatusData{
		UserID:   userID,
		IsOnline: online,
	})
	evt, _ := json.Marshal(WSEvent{Type: "user_online", Data: data})
	return evt
}

type MessageStatusData struct {
	MessageIDs []int64 `json:"message_ids"`
	DialogID   int64   `json:"dialog_id"`
	Status     string  `json:"status"` // "delivered" or "read"
	UserID     int64   `json:"user_id"`
}

func NewMessageStatusEvent(messageIDs []int64, dialogID int64, status string, userID int64) []byte {
	data, _ := json.Marshal(MessageStatusData{
		MessageIDs: messageIDs,
		DialogID:   dialogID,
		Status:     status,
		UserID:     userID,
	})
	evt, _ := json.Marshal(WSEvent{Type: "message_status", Data: data})
	return evt
}

func (h *Hub) HandleWS(c *gin.Context) {
	val, ok := c.Get("user_id")
	if !ok {
		c.AbortWithStatus(http.StatusUnauthorized)
		return
	}
	userID, ok := val.(int64)
	if !ok {
		c.AbortWithStatus(http.StatusUnauthorized)
		return
	}
	username, _ := c.Get("username")
	uname, _ := username.(string)

	conn, err := upgrader.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		log.Printf("ws upgrade failed: %v", err)
		return
	}

	h.addConn(uint64(userID), conn)
	defer func() {
		h.removeConn(uint64(userID), conn)
		conn.Close()
	}()

	for {
		_, raw, err := conn.ReadMessage()
		if err != nil {
			break
		}

		var evt WSEvent
		if err := json.Unmarshal(raw, &evt); err != nil {
			continue
		}

		switch evt.Type {
		case "typing":
			var td struct {
				DialogID int64   `json:"dialog_id"`
				UserIDs  []int64 `json:"user_ids"`
			}
			if err := json.Unmarshal(evt.Data, &td); err != nil {
				continue
			}
			payload := NewTypingEvent(td.DialogID, userID, uname)
			uids := make([]uint64, 0, len(td.UserIDs))
			for _, id := range td.UserIDs {
				if id != userID {
					uids = append(uids, uint64(id))
				}
			}
			h.BroadcastNewMessage(uids, payload)

		case "ping":
			resp, _ := json.Marshal(WSEvent{Type: "pong"})
			_ = conn.WriteMessage(websocket.TextMessage, resp)

		case "call_offer", "call_answer", "call_ice_candidate", "call_hangup":
			h.handleCallSignaling(evt, userID, uname)
		}
	}
}

func (h *Hub) handleCallSignaling(evt WSEvent, callerID int64, callerName string) {
	var signalData struct {
		DialogID     int64  `json:"dialog_id"`
		TargetUserID int64  `json:"target_user_id"`
		SDP          string `json:"sdp,omitempty"`
		Type         string `json:"type,omitempty"`
		Video        bool   `json:"video,omitempty"`
		Candidate    string `json:"candidate,omitempty"`
		SDPMid       string `json:"sdpMid,omitempty"`
		SDPMLineIdx  int    `json:"sdpMLineIndex,omitempty"`
	}

	if err := json.Unmarshal(evt.Data, &signalData); err != nil {
		log.Printf("call signaling parse error: %v", err)
		return
	}

	var responseData map[string]interface{}

	switch evt.Type {
	case "call_offer":
		responseData = map[string]interface{}{
			"dialog_id":   signalData.DialogID,
			"caller_id":   callerID,
			"caller_name": callerName,
			"sdp":         signalData.SDP,
			"type":        signalData.Type,
			"video":       signalData.Video,
		}
	case "call_answer":
		responseData = map[string]interface{}{
			"dialog_id": signalData.DialogID,
			"caller_id": callerID,
			"sdp":       signalData.SDP,
			"type":      signalData.Type,
		}
	case "call_ice_candidate":
		responseData = map[string]interface{}{
			"dialog_id":     signalData.DialogID,
			"caller_id":     callerID,
			"candidate":     signalData.Candidate,
			"sdpMid":        signalData.SDPMid,
			"sdpMLineIndex": signalData.SDPMLineIdx,
		}
	case "call_hangup":
		responseData = map[string]interface{}{
			"dialog_id": signalData.DialogID,
			"caller_id": callerID,
		}
	}

	data, _ := json.Marshal(responseData)
	payload, _ := json.Marshal(WSEvent{Type: evt.Type, Data: data})

	h.BroadcastNewMessage([]uint64{uint64(signalData.TargetUserID)}, payload)
}

func (h *Hub) BroadcastNewMessage(userIDs []uint64, payload []byte) {
	h.mu.RLock()
	defer h.mu.RUnlock()

	for _, uid := range userIDs {
		conns := h.conns[uid]
		for conn := range conns {
			if err := conn.WriteMessage(websocket.TextMessage, payload); err != nil {
				log.Printf("ws write error: %v", err)
			}
		}
	}
}

func (h *Hub) addConn(userID uint64, conn *websocket.Conn) {
	h.mu.Lock()
	wasOffline := len(h.conns[userID]) == 0
	if h.conns[userID] == nil {
		h.conns[userID] = make(map[*websocket.Conn]struct{})
	}
	h.conns[userID][conn] = struct{}{}
	h.mu.Unlock()

	if wasOffline && h.onlineCallback != nil {
		h.onlineCallback(int64(userID), true)
	}
}

func (h *Hub) removeConn(userID uint64, conn *websocket.Conn) {
	h.mu.Lock()
	nowOffline := false
	if conns := h.conns[userID]; conns != nil {
		delete(conns, conn)
		if len(conns) == 0 {
			delete(h.conns, userID)
			nowOffline = true
		}
	}
	h.mu.Unlock()

	if nowOffline && h.onlineCallback != nil {
		h.onlineCallback(int64(userID), false)
	}
}
