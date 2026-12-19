defmodule Fleetms.Repo.TenantMigrations.Stage4NotificationsAudit do
  @moduledoc "Stage 4: notifications, delivery log, settings, audit log. Idempotent."
  use Ecto.Migration

  def up do
    p = prefix()

    execute("""
    CREATE TABLE IF NOT EXISTS "#{p}".notification_settings (
      id integer PRIMARY KEY CHECK (id = 1),
      email_enabled boolean NOT NULL DEFAULT false,
      whatsapp_enabled boolean NOT NULL DEFAULT false,
      email_from text,
      maintenance_emails text,
      whatsapp_maintenance_numbers text,
      locale text NOT NULL DEFAULT 'ar',
      updated_at timestamptz NOT NULL DEFAULT now()
    )
    """)

    execute(
      "INSERT INTO \"#{p}\".notification_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING"
    )

    execute("""
    CREATE TABLE IF NOT EXISTS "#{p}".notifications (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      user_id uuid,
      audience text NOT NULL DEFAULT 'maintenance',
      event_type text NOT NULL,
      title_ar text NOT NULL, title_en text NOT NULL,
      body_ar text, body_en text,
      related_type text, related_id text,
      vehicle_id uuid, breakdown_id uuid,
      dedupe_key text UNIQUE,
      read_at timestamptz,
      inserted_at timestamptz NOT NULL DEFAULT now()
    )
    """)

    execute("""
    CREATE TABLE IF NOT EXISTS "#{p}".notification_deliveries (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      channel text NOT NULL, event_type text NOT NULL,
      recipient text NOT NULL, subject text, body text,
      status text NOT NULL DEFAULT 'pending', error text,
      related_type text, related_id text,
      dedupe_key text UNIQUE,
      sent_at timestamptz,
      inserted_at timestamptz NOT NULL DEFAULT now()
    )
    """)

    execute("""
    CREATE TABLE IF NOT EXISTS "#{p}".audit_logs (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      user_id uuid, user_email text,
      action text NOT NULL,
      entity_type text, entity_id text,
      old_value jsonb, new_value jsonb,
      vehicle_id uuid, breakdown_id uuid,
      inserted_at timestamptz NOT NULL DEFAULT now()
    )
    """)

    for {t, c} <- [
          {"notifications", "user_id, read_at"},
          {"notifications", "event_type, inserted_at DESC"},
          {"notification_deliveries", "channel, status, inserted_at DESC"},
          {"audit_logs", "inserted_at DESC"},
          {"audit_logs", "entity_type, entity_id"},
          {"audit_logs", "user_id"}
        ] do
      name = "idx_#{t}_#{:erlang.phash2(c)}"
      execute("CREATE INDEX IF NOT EXISTS #{name} ON \"#{p}\".#{t} (#{c})")
    end
  end

  def down do
    p = prefix()

    for t <- ~w(audit_logs notification_deliveries notifications notification_settings) do
      execute("DROP TABLE IF EXISTS \"#{p}\".#{t}")
    end
  end
end
