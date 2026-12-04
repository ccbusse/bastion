-- Aktiver Tenant je Sitzung statt je Konto (Sicherheitsanalyse F-06): Ein System-Admin, der in einer Sitzung (z. B. der
-- Browser-Erweiterung) den Tenant wechselt, ändert damit nicht mehr den Kontext seiner anderen Sitzungen. Leer bei
-- normalen Benutzern und bei Sitzungen von vor diesem Update: dann gilt wie bisher users.tenant_id.
ALTER TABLE sessions ADD COLUMN active_tenant_id uuid
    CONSTRAINT fk_sessions_tenants_active_tenant_id REFERENCES tenants (id) ON DELETE SET NULL;
