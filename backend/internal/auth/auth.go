package auth

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"regexp"
	"strings"
	"time"

	"messenger-backend/internal/domain"

	"github.com/gin-gonic/gin"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

type Service struct {
	redis *redis.Client
	users *domain.UserRepository
}

func NewService(r *redis.Client, users *domain.UserRepository) *Service {
	return &Service{redis: r, users: users}
}

type Session struct {
	UserID   int64     `json:"user_id"`
	Username string    `json:"username"`
	Created  time.Time `json:"created"`
}

type Tokens struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
}

const (
	sessionPrefix = "session:"
	refreshPrefix = "refresh:"
	accessTTL     = 1 * time.Hour
	refreshTTL    = 30 * 24 * time.Hour
)

var usernameRe = regexp.MustCompile(`^[a-zA-Z0-9_]{3,32}$`)

func (s *Service) Register(ctx context.Context, username, password string) (*domain.User, Tokens, error) {
	username = strings.TrimSpace(username)
	if !usernameRe.MatchString(username) {
		return nil, Tokens{}, fmt.Errorf("invalid_username")
	}
	if len(password) < 6 {
		return nil, Tokens{}, fmt.Errorf("password_too_short")
	}

	hash, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	if err != nil {
		return nil, Tokens{}, err
	}

	user, err := s.users.Create(ctx, username, string(hash))
	if err != nil {
		if strings.Contains(err.Error(), "duplicate") || strings.Contains(err.Error(), "unique") {
			return nil, Tokens{}, fmt.Errorf("username_taken")
		}
		return nil, Tokens{}, err
	}

	tokens, err := s.createSession(ctx, user)
	if err != nil {
		return nil, Tokens{}, err
	}
	return user, tokens, nil
}

func (s *Service) Login(ctx context.Context, username, password string) (*domain.User, Tokens, error) {
	username = strings.TrimSpace(username)
	user, err := s.users.GetByUsername(ctx, username)
	if err != nil {
		return nil, Tokens{}, fmt.Errorf("invalid_credentials")
	}

	if err := bcrypt.CompareHashAndPassword([]byte(user.PasswordHash), []byte(password)); err != nil {
		return nil, Tokens{}, fmt.Errorf("invalid_credentials")
	}

	tokens, err := s.createSession(ctx, user)
	if err != nil {
		return nil, Tokens{}, err
	}
	return user, tokens, nil
}

func (s *Service) Refresh(ctx context.Context, refreshToken string) (Tokens, error) {
	data, err := s.redis.Get(ctx, refreshPrefix+refreshToken).Bytes()
	if err != nil {
		return Tokens{}, fmt.Errorf("invalid_refresh")
	}
	var sess Session
	if err := json.Unmarshal(data, &sess); err != nil {
		return Tokens{}, fmt.Errorf("invalid_refresh")
	}

	newAccess := randomToken(32)
	newRefresh := randomToken(32)
	sb, _ := json.Marshal(sess)

	pipe := s.redis.Pipeline()
	pipe.Del(ctx, refreshPrefix+refreshToken)
	pipe.Set(ctx, sessionPrefix+newAccess, sb, accessTTL)
	pipe.Set(ctx, refreshPrefix+newRefresh, sb, refreshTTL)
	if _, err := pipe.Exec(ctx); err != nil {
		return Tokens{}, err
	}
	return Tokens{AccessToken: newAccess, RefreshToken: newRefresh}, nil
}

func (s *Service) Logout(ctx context.Context, accessToken, refreshToken string) error {
	pipe := s.redis.Pipeline()
	if accessToken != "" {
		pipe.Del(ctx, sessionPrefix+accessToken)
	}
	if refreshToken != "" {
		pipe.Del(ctx, refreshPrefix+refreshToken)
	}
	_, err := pipe.Exec(ctx)
	return err
}

func (s *Service) createSession(ctx context.Context, user *domain.User) (Tokens, error) {
	access := randomToken(32)
	refresh := randomToken(32)
	sess := Session{
		UserID:   user.ID,
		Username: user.Username,
		Created:  time.Now().UTC(),
	}
	sb, _ := json.Marshal(sess)

	pipe := s.redis.Pipeline()
	pipe.Set(ctx, sessionPrefix+access, sb, accessTTL)
	pipe.Set(ctx, refreshPrefix+refresh, sb, refreshTTL)
	if _, err := pipe.Exec(ctx); err != nil {
		return Tokens{}, err
	}
	return Tokens{AccessToken: access, RefreshToken: refresh}, nil
}

func randomToken(n int) string {
	buf := make([]byte, n)
	if _, err := rand.Read(buf); err != nil {
		panic(err)
	}
	return hex.EncodeToString(buf)
}

// Middleware validates bearer token and sets user_id/username in context.
func (s *Service) Middleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		token, ok := extractToken(c)
		if !ok {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "missing_token"})
			return
		}

		data, err := s.redis.Get(c.Request.Context(), sessionPrefix+token).Bytes()
		if err != nil {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "invalid_token"})
			return
		}
		var sess Session
		if err := json.Unmarshal(data, &sess); err != nil {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{"error": "invalid_token"})
			return
		}

		c.Set("user_id", sess.UserID)
		c.Set("username", sess.Username)
		c.Set("access_token", token)
		c.Next()
	}
}

func extractToken(c *gin.Context) (string, bool) {
	if t := strings.TrimSpace(c.Query("token")); t != "" {
		return t, true
	}
	authHeader := c.GetHeader("Authorization")
	if authHeader == "" {
		return "", false
	}
	parts := strings.SplitN(authHeader, " ", 2)
	if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
		return "", false
	}
	token := strings.TrimSpace(parts[1])
	if token == "" {
		return "", false
	}
	return token, true
}
