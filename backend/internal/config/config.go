package config

import "os"

type Config struct {
	DBDSN      string
	RedisAddr  string
	JWTSecret  string
	APIAddr    string
	SMSEnabled bool
	SMSAPIURL  string
	SMSAPIKey  string
	SMSFrom    string
}

func Load() Config {
	return Config{
		DBDSN:      getenv("DB_DSN", "postgres://messenger:messenger@localhost:5432/messenger?sslmode=disable"),
		RedisAddr:  getenv("REDIS_ADDR", "localhost:6379"),
		JWTSecret:  getenv("JWT_SECRET", "dev-secret-change-me"),
		APIAddr:    getenv("API_ADDR", ":8080"),
		SMSEnabled: getenv("SMS_ENABLED", "") == "1",
		SMSAPIURL:  getenv("SMS_API_URL", ""),
		SMSAPIKey:  getenv("SMS_API_KEY", ""),
		SMSFrom:    getenv("SMS_FROM", ""),
	}
}

func getenv(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

