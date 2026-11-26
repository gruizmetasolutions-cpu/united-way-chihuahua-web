-- ============================================================================
-- United Way Chihuahua Web (DEV-UWCHIHUAHUA)
-- Esquema Consolidado de Base de Datos — CMS Blindado de Portada (/api/cms/)
-- Motor: MySQL 8.0+ / MariaDB 10.6+ (InnoDB, utf8mb4_unicode_ci)
-- Seguridad: Aislado físicamente de la base de datos de WordPress (/wp/)
-- ============================================================================

SET NAMES utf8mb4;
SET time_zone = '-07:00';

-- ----------------------------------------------------------------------------
-- 1. Usuarios Administrativos del CMS (2 Roles: editor / admin)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_users (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    email VARCHAR(190) NOT NULL,
    full_name VARCHAR(150) NOT NULL,
    password_hash VARCHAR(255) NOT NULL COMMENT 'Argon2id o Bcrypt cost >= 12',
    role ENUM('editor', 'admin') NOT NULL DEFAULT 'editor' COMMENT 'editor: borrador/revision | admin: aprueba/publica/rollback',
    totp_secret_enc VARCHAR(512) NULL COMMENT 'Secreto TOTP cifrado en reposo (AES-256-GCM)',
    totp_enabled TINYINT(1) NOT NULL DEFAULT 0,
    is_active TINYINT(1) NOT NULL DEFAULT 1,
    failed_attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
    locked_until DATETIME NULL,
    last_login_at DATETIME NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_cms_users_email (email),
    KEY idx_cms_users_role_active (role, is_active)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 2. Desafíos Temporales 2FA (TOTP / OTP por Correo)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_auth_challenges (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    challenge_hash CHAR(64) NOT NULL COMMENT 'SHA-256 del challengeToken temporal',
    otp_code_hash CHAR(64) NULL COMMENT 'SHA-256 del código OTP de respaldo si aplica',
    channel ENUM('totp', 'email_otp') NOT NULL DEFAULT 'totp',
    ip_address VARCHAR(45) NOT NULL,
    attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
    expires_at DATETIME NOT NULL,
    consumed_at DATETIME NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_cms_challenges_hash (challenge_hash),
    KEY idx_cms_challenges_user (user_id, expires_at),
    CONSTRAINT fk_cms_challenges_user FOREIGN KEY (user_id) REFERENCES cms_users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 3. Sesiones Activas (Cookies HttpOnly + Secure + SameSite=Strict + CSRF)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_sessions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    session_token_hash CHAR(64) NOT NULL COMMENT 'SHA-256 del token de cookie HttpOnly',
    csrf_token CHAR(64) NOT NULL COMMENT 'Token CSRF validado en header X-CSRF-Token',
    ip_address VARCHAR(45) NOT NULL,
    user_agent VARCHAR(255) NOT NULL DEFAULT '',
    last_activity_at DATETIME NOT NULL,
    expires_at DATETIME NOT NULL,
    revoked_at DATETIME NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_cms_sessions_token (session_token_hash),
    KEY idx_cms_sessions_user_active (user_id, revoked_at, expires_at),
    CONSTRAINT fk_cms_sessions_user FOREIGN KEY (user_id) REFERENCES cms_users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 4. Revisiones Versionadas de la Portada (Flujo Maker-Checker + Rollback)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_home_revisions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    version_number INT UNSIGNED NOT NULL COMMENT 'Consecutivo de versión publicada o borrador',
    status ENUM('draft', 'pending_review', 'published', 'archived', 'rejected') NOT NULL DEFAULT 'draft',
    payload_json LONGTEXT NOT NULL COMMENT 'JSON validado estrictamente con los bloques de Portada',
    payload_checksum CHAR(64) NOT NULL COMMENT 'SHA-256 de payload_json para detección de alteraciones',
    change_summary VARCHAR(280) NOT NULL DEFAULT '',
    created_by BIGINT UNSIGNED NOT NULL,
    submitted_by BIGINT UNSIGNED NULL,
    submitted_at DATETIME NULL,
    reviewed_by BIGINT UNSIGNED NULL,
    reviewed_at DATETIME NULL,
    review_notes TEXT NULL,
    published_at DATETIME NULL,
    source_revision_id BIGINT UNSIGNED NULL COMMENT 'Referencia cuando se genera mediante rollback',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_cms_revisions_status (status, published_at),
    KEY idx_cms_revisions_version (version_number),
    CONSTRAINT fk_cms_rev_created_by FOREIGN KEY (created_by) REFERENCES cms_users(id),
    CONSTRAINT fk_cms_rev_submitted_by FOREIGN KEY (submitted_by) REFERENCES cms_users(id),
    CONSTRAINT fk_cms_rev_reviewed_by FOREIGN KEY (reviewed_by) REFERENCES cms_users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 5. Catálogo de Activos Multimedia Validados (WebP Re-codificados)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_media_assets (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    original_filename VARCHAR(255) NOT NULL,
    stored_filename VARCHAR(255) NOT NULL,
    public_url VARCHAR(500) NOT NULL,
    mime_type VARCHAR(60) NOT NULL DEFAULT 'image/webp',
    size_bytes INT UNSIGNED NOT NULL,
    width SMALLINT UNSIGNED NOT NULL,
    height SMALLINT UNSIGNED NOT NULL,
    sha256_hash CHAR(64) NOT NULL,
    alt_text VARCHAR(255) NOT NULL DEFAULT '',
    uploaded_by BIGINT UNSIGNED NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_cms_media_stored (stored_filename),
    KEY idx_cms_media_uploaded_by (uploaded_by, created_at),
    CONSTRAINT fk_cms_media_user FOREIGN KEY (uploaded_by) REFERENCES cms_users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 6. Bitácora Inmutable de Auditoría (Append-Only)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_audit_logs (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NULL,
    action VARCHAR(80) NOT NULL COMMENT 'LOGIN_OK, LOGIN_FAIL, 2FA_FAIL, DRAFT_SAVE, SUBMIT_REVIEW, APPROVE_PUBLISH, REJECT, ROLLBACK, MEDIA_UPLOAD',
    entity_type VARCHAR(50) NOT NULL DEFAULT 'home_revision',
    entity_id BIGINT UNSIGNED NULL,
    ip_address VARCHAR(45) NOT NULL,
    user_agent VARCHAR(255) NOT NULL DEFAULT '',
    before_json LONGTEXT NULL,
    after_json LONGTEXT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_cms_audit_action_date (action, created_at),
    KEY idx_cms_audit_user (user_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- 7. Registro de Intentos de Acceso (Rate Limiting y Alertas de Seguridad)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cms_login_attempts (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    email VARCHAR(190) NOT NULL,
    ip_address VARCHAR(45) NOT NULL,
    success TINYINT(1) NOT NULL DEFAULT 0,
    failure_reason VARCHAR(100) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_cms_attempts_ip_date (ip_address, created_at),
    KEY idx_cms_attempts_email_date (email, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ----------------------------------------------------------------------------
-- NOTA OPERATIVA DE PROVISIONAMIENTO INICIAL:
-- No se incluyen contraseñas ni secretos en este archivo SQL.
-- Los usuarios iniciales (Admin y Editor) deben crearse mediante script CLI
-- seguro en el servidor (/api/cms/bin/create-user.php) usando PASSWORD_ARGON2ID
-- y activación obligatoria de 2FA en el primer ingreso.
-- ----------------------------------------------------------------------------
