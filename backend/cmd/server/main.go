package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"time"

	"messenger-backend/internal/auth"
	"messenger-backend/internal/cache"
	"messenger-backend/internal/config"
	"messenger-backend/internal/db"
	"messenger-backend/internal/domain"
	httptransport "messenger-backend/internal/http"
	"messenger-backend/internal/ws"

	"github.com/gin-gonic/gin"
)

func main() {
	cfg := config.Load()

	pg := db.NewPool(cfg.DBDSN)
	rdb := cache.NewClient(cfg.RedisAddr)

	userRepo := domain.NewUserRepository(pg)
	dialogRepo := domain.NewDialogRepository(pg)
	msgRepo := domain.NewMessageRepository(pg)
	fileRepo := domain.NewFileRepository(pg)
	callRepo := domain.NewCallRepository(pg)

	authSvc := auth.NewService(rdb, userRepo)
	hub := ws.NewHub()

	hub.SetOnlineCallback(func(userID int64, online bool) {
		ctx := context.Background()
		_ = userRepo.SetOnline(ctx, userID, online)
	})

	uploadPath := os.Getenv("UPLOAD_PATH")
	if uploadPath == "" {
		uploadPath = "/app/uploads"
	}
	if err := os.MkdirAll(uploadPath, 0755); err != nil {
		log.Printf("Warning: could not create upload directory: %v", err)
	}

	router := gin.New()
	router.Use(gin.Logger(), gin.Recovery())
	router.MaxMultipartMemory = 50 << 20

	router.GET("/health", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{
			"status":    "ok",
			"timestamp": time.Now().UTC(),
		})
	})

	h := &httptransport.Handlers{
		Auth:       authSvc,
		Users:      userRepo,
		Dialogs:    dialogRepo,
		Messages:   msgRepo,
		Files:      fileRepo,
		Calls:      callRepo,
		Hub:        hub,
		UploadPath: uploadPath,
	}
	httptransport.RegisterRoutes(router, h, authSvc, hub)

	log.Printf("Starting API server on %s", cfg.APIAddr)
	if err := router.Run(cfg.APIAddr); err != nil {
		log.Fatalf("server exited: %v", err)
	}
}
