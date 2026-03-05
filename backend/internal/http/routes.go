package http

import (
	"net/http"

	"messenger-backend/internal/auth"
	"messenger-backend/internal/ws"

	"github.com/gin-gonic/gin"
)

func RegisterRoutes(r *gin.Engine, h *Handlers, authSvc *auth.Service, hub *ws.Hub) {
	api := r.Group("/api/v1")

	authGroup := api.Group("/auth")
	{
		authGroup.POST("/register", h.Register)
		authGroup.POST("/login", h.Login)
		authGroup.POST("/refresh", h.Refresh)
	}

	me := api.Group("/me")
	me.Use(authSvc.Middleware())
	{
		me.GET("", h.GetMe)
		me.PATCH("", h.UpdateMe)
		me.POST("/avatar", h.UploadAvatar)
	}

	users := api.Group("/users")
	users.Use(authSvc.Middleware())
	{
		users.GET("/search", h.SearchUsers)
		users.GET("/:id/online", h.GetUserOnlineStatus)
	}

	calls := api.Group("/calls")
	calls.Use(authSvc.Middleware())
	{
		calls.GET("", h.ListCallHistory)
	}

	dialogs := api.Group("/dialogs")
	dialogs.Use(authSvc.Middleware())
	{
		dialogs.GET("", h.ListDialogs)
		dialogs.POST("", h.CreateDialog)
		dialogs.GET("/:id", h.GetDialog)
		dialogs.GET("/:id/messages", h.ListMessages)
		dialogs.POST("/:id/messages", h.SendMessage)
		dialogs.POST("/:id/messages/read", h.MarkMessagesRead)
		dialogs.POST("/:id/messages/delivered", h.MarkMessagesDelivered)
		dialogs.GET("/:id/calls", h.ListDialogCalls)
	}

	files := api.Group("/files")
	files.Use(authSvc.Middleware())
	{
		files.POST("/upload", h.UploadFile)
	}

	logoutGroup := api.Group("/auth")
	logoutGroup.Use(authSvc.Middleware())
	{
		logoutGroup.POST("/logout", h.Logout)
	}

	r.GET("/ws", authSvc.Middleware(), hub.HandleWS)

	r.Static("/uploads", h.UploadPath)

	r.GET("/healthz", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{"status": "ok"})
	})
}
