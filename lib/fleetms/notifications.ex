defmodule Fleetms.Notifications do
  @moduledoc """
  Stage 4: in-app notifications, expiry alerts, email/WhatsApp delivery
  preparation and audit log. Secrets come only from environment variables;
  nothing is sent externally unless the admin enables the channel AND the
  environment is configured. All functions are tenant-scoped raw SQL and
  never raise into callers (notification failures must not break operations).
  """
  require Logger
  alias Fleetms.Accounts.Roles

  # ---------- settings ----------
  def settings(tenant) do
    case q(
           tenant,
           "SELECT email_enabled, whatsapp_enabled, email_from, maintenance_emails, whatsapp_maintenance_numbers, locale FROM notification_settings WHERE id=1"
         ) do
      [[e, w, from, emails, numbers, locale]] ->
        %{
          email_enabled: e,
          whatsapp_enabled: w,
          email_from: from,
          maintenance_emails: emails,
          whatsapp_maintenance_numbers: numbers,
          locale: locale || "ar"
        }

      _ ->
        %{
          email_enabled: false,
          whatsapp_enabled: false,
          email_from: nil,
          maintenance_emails: nil,
          whatsapp_maintenance_numbers: nil,
          locale: "ar"
        }
    end
  end

  def save_settings(tenant, actor, params) do
    if Roles.company_admin?(actor && actor.roles) do
      exec(
        tenant,
        """
        INSERT INTO notification_settings (id, email_enabled, whatsapp_enabled, email_from, maintenance_emails, whatsapp_maintenance_numbers, locale, updated_at)
        VALUES (1,$1,$2,$3,$4,$5,$6,now())
        ON CONFLICT (id) DO UPDATE SET email_enabled=$1, whatsapp_enabled=$2, email_from=$3,
          maintenance_emails=$4, whatsapp_maintenance_numbers=$5, locale=$6, updated_at=now()
        """,
        [
          truthy(params["email_enabled"]),
          truthy(params["whatsapp_enabled"]),
          blank(params["email_from"]),
          blank(params["maintenance_emails"]),
          blank(params["whatsapp_maintenance_numbers"]),
          params["locale"] || "ar"
        ]
      )

      audit(tenant, actor, "notification_settings_updated", "settings", "1", nil, %{
        "email_enabled" => truthy(params["email_enabled"]),
        "whatsapp_enabled" => truthy(params["whatsapp_enabled"])
      })

      :ok
    else
      {:error, :forbidden}
    end
  end

  def email_configured?,
    do:
      System.get_env("SMTP_HOST") not in [nil, ""] or
        System.get_env("MAILER_API_KEY") not in [nil, ""]

  def whatsapp_configured?,
    do:
      System.get_env("WHATSAPP_ACCESS_TOKEN") not in [nil, ""] and
        System.get_env("WHATSAPP_PHONE_NUMBER_ID") not in [nil, ""]

  # ---------- in-app ----------
  def notify(tenant, attrs) do
    exec(
      tenant,
      """
      INSERT INTO notifications (user_id, audience, event_type, title_ar, title_en, body_ar, body_en, related_type, related_id, vehicle_id, breakdown_id, dedupe_key)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) ON CONFLICT (dedupe_key) DO NOTHING
      """,
      [
        uuid(attrs[:user_id]),
        attrs[:audience] || "maintenance",
        attrs.event_type,
        attrs.title_ar,
        attrs.title_en,
        attrs[:body_ar],
        attrs[:body_en],
        attrs[:related_type],
        attrs[:related_id] && to_string(attrs[:related_id]),
        uuid(attrs[:vehicle_id]),
        uuid(attrs[:breakdown_id]),
        attrs[:dedupe_key]
      ]
    )

    :ok
  rescue
    e ->
      Logger.warning("notify failed: #{Exception.message(e)}")
      :error
  end

  def list_for_user(tenant, user, limit \\ 100) do
    audiences = audiences_for(user)

    rows =
      q(
        tenant,
        """
          SELECT id::text, event_type, title_ar, title_en, body_ar, body_en, related_type, related_id, read_at, inserted_at
          FROM notifications
          WHERE user_id = $1 OR (user_id IS NULL AND audience = ANY($2))
          ORDER BY inserted_at DESC LIMIT $3
        """,
        [uuid(user.id), audiences, limit]
      )

    Enum.map(rows, fn [id, ev, ta, te, ba, be, rt, rid, read, ins] ->
      %{
        id: id,
        event_type: ev,
        title_ar: ta,
        title_en: te,
        body_ar: ba,
        body_en: be,
        related_type: rt,
        related_id: rid,
        read_at: read,
        inserted_at: ins
      }
    end)
  end

  def unread_count(tenant, user) do
    case q(
           tenant,
           "SELECT count(*) FROM notifications WHERE read_at IS NULL AND (user_id=$1 OR (user_id IS NULL AND audience = ANY($2)))",
           [uuid(user.id), audiences_for(user)]
         ) do
      [[n]] -> n
      _ -> 0
    end
  end

  def mark_read(tenant, user, id) do
    exec(
      tenant,
      "UPDATE notifications SET read_at=now() WHERE id=$1 AND read_at IS NULL AND (user_id=$2 OR (user_id IS NULL AND audience = ANY($3)))",
      [uuid(id), uuid(user.id), audiences_for(user)]
    )

    :ok
  end

  def mark_all_read(tenant, user) do
    exec(
      tenant,
      "UPDATE notifications SET read_at=now() WHERE read_at IS NULL AND (user_id=$1 OR (user_id IS NULL AND audience = ANY($2)))",
      [uuid(user.id), audiences_for(user)]
    )

    :ok
  end

  defp audiences_for(user) do
    cond do
      Roles.company_admin?(user.roles) -> ["all", "maintenance", "admin", "employee"]
      Roles.maintenance_team?(user.roles) -> ["all", "maintenance", "employee"]
      true -> ["all", "employee"]
    end
  end

  # ---------- audit ----------
  def audit(tenant, actor, action, entity_type, entity_id, old, new, opts \\ []) do
    exec(
      tenant,
      """
      INSERT INTO audit_logs (user_id, user_email, action, entity_type, entity_id, old_value, new_value, vehicle_id, breakdown_id)
      VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7::jsonb,$8,$9)
      """,
      [
        actor && uuid(actor.id),
        actor && to_string(actor.email),
        action,
        entity_type,
        entity_id && to_string(entity_id),
        json(old),
        json(new),
        uuid(opts[:vehicle_id]),
        uuid(opts[:breakdown_id])
      ]
    )

    :ok
  rescue
    e ->
      Logger.warning("audit failed: #{Exception.message(e)}")
      :error
  end

  def list_audit(tenant, actor, filters \\ %{}, page \\ 1, per_page \\ 50) do
    if Roles.company_admin?(actor && actor.roles) do
      page = max(page, 1)
      per_page = per_page |> max(1) |> min(200)
      params = [blank(filters["q"]), date(filters["from"]), date(filters["to"])]

      where = """
        WHERE ($1::text IS NULL OR action ILIKE '%' || $1 || '%' OR entity_type ILIKE '%' || $1 || '%' OR user_email ILIKE '%' || $1 || '%')
          AND ($2::date IS NULL OR inserted_at::date >= $2)
          AND ($3::date IS NULL OR inserted_at::date <= $3)
      """

      [[total]] = q(tenant, "SELECT count(*) FROM audit_logs " <> where, params)

      rows =
        q(
          tenant,
          "SELECT id::text, user_email, action, entity_type, entity_id, old_value, new_value, inserted_at FROM audit_logs " <>
            where <> " ORDER BY inserted_at DESC LIMIT $4 OFFSET $5",
          params ++ [per_page, (page - 1) * per_page]
        )

      {:ok,
       Enum.map(rows, fn [id, email, action, et, eid, old, new, ins] ->
         %{
           id: id,
           user_email: email,
           action: action,
           entity_type: et,
           entity_id: eid,
           old_value: old,
           new_value: new,
           inserted_at: ins
         }
       end), total}
    else
      {:error, :forbidden}
    end
  end

  # ---------- events ----------
  @doc "Breakdown created / status changed / ready / high priority."
  def breakdown_event(tenant, actor, issue, kind, old_status \\ nil) do
    num = issue.issue_number

    {ta, te} =
      case kind do
        :created -> {"بلاغ عطل جديد ##{num}", "New breakdown report ##{num}"}
        :ready -> {"المركبة جاهزة للاستلام ##{num}", "Vehicle ready for collection ##{num}"}
        _ -> {"تغيّرت حالة البلاغ ##{num}", "Breakdown ##{num} status changed"}
      end

    body_ar =
      "#{issue.title} — #{issue.plate_number} — #{issue.project_name} #{issue.project_number} — الحالة: #{issue.status} — الأولوية: #{issue.priority}"

    body_en =
      "#{issue.title} — #{issue.plate_number} — #{issue.project_name} #{issue.project_number} — Status: #{issue.status} — Priority: #{issue.priority}"

    event = "breakdown_#{kind}"

    notify(tenant, %{
      event_type: event,
      audience: "maintenance",
      title_ar: ta,
      title_en: te,
      body_ar: body_ar,
      body_en: body_en,
      related_type: "breakdown",
      related_id: issue.id,
      vehicle_id: issue.vehicle_id,
      breakdown_id: issue.id,
      dedupe_key: if(kind == :created, do: "breakdown_created:#{issue.id}", else: nil)
    })

    if issue.priority in [:High, "High"] and kind == :created do
      notify(tenant, %{
        event_type: "high_priority",
        audience: "maintenance",
        title_ar: "بلاغ أولوية عالية ##{num}",
        title_en: "High priority breakdown ##{num}",
        body_ar: body_ar,
        body_en: body_en,
        related_type: "breakdown",
        related_id: issue.id,
        vehicle_id: issue.vehicle_id,
        breakdown_id: issue.id,
        dedupe_key: "high_priority:#{issue.id}"
      })
    end

    if kind != :created and issue.reported_by_id do
      notify(tenant, %{
        event_type: event,
        audience: "employee",
        user_id: issue.reported_by_id,
        title_ar: ta,
        title_en: te,
        body_ar: body_ar,
        body_en: body_en,
        related_type: "breakdown",
        related_id: issue.id,
        vehicle_id: issue.vehicle_id,
        breakdown_id: issue.id
      })
    end

    audit(
      tenant,
      actor,
      event,
      "breakdown",
      issue.id,
      old_status && %{"status" => to_string(old_status)},
      %{
        "status" => to_string(issue.status),
        "priority" => to_string(issue.priority),
        "title" => issue.title
      },
      vehicle_id: issue.vehicle_id,
      breakdown_id: issue.id
    )

    dispatch(tenant, event, ta, te, body_ar, body_en, issue)
    :ok
  rescue
    e ->
      Logger.warning("breakdown_event failed: #{Exception.message(e)}")
      :error
  end

  def invoice_event(tenant, actor, invoice, kind, old \\ nil) do
    pending = invoice.status in [:Pending, "Pending"]
    event = if pending, do: "invoice_pending", else: "invoice_#{kind}"
    ta = "فاتورة #{invoice.invoice_number} — #{invoice.status}"
    te = "Invoice #{invoice.invoice_number} — #{invoice.status}"

    body =
      "#{invoice.project_name} #{invoice.project_number} — #{invoice.plate_number} — الإجمالي: #{invoice.total_amount}"

    notify(tenant, %{
      event_type: event,
      audience: "maintenance",
      title_ar: ta,
      title_en: te,
      body_ar: body,
      body_en: body,
      related_type: "invoice",
      related_id: invoice.id,
      vehicle_id: invoice.vehicle_id,
      breakdown_id: invoice.breakdown_id
    })

    audit(
      tenant,
      actor,
      event,
      "invoice",
      invoice.id,
      old,
      %{
        "status" => to_string(invoice.status),
        "total" => to_string(invoice.total_amount),
        "amount" => to_string(invoice.amount),
        "vat" => to_string(invoice.vat)
      },
      vehicle_id: invoice.vehicle_id,
      breakdown_id: invoice.breakdown_id
    )

    dispatch(tenant, event, ta, te, body, body, invoice)
    :ok
  rescue
    e ->
      Logger.warning("invoice_event failed: #{Exception.message(e)}")
      :error
  end

  # ---------- expiry scan ----------
  @doc "Creates 30/15-day expiry notifications once per stage; returns count created."
  def scan_expiry(tenant, today \\ Date.utc_today()) do
    rows =
      q(tenant, """
        SELECT v.id::text, v.vehicle_number, v.license_plate, p.name, p.project_code, c.name_ar, c.name_en,
               v.registration_expiry_date, v.insurance_expiry_date, v.inspection_expiry_date,
               d.name, d.mobile, p.email, p.mobile
        FROM vehicles v
        LEFT JOIN projects p ON p.id = v.project_id
        LEFT JOIN cities c ON c.id = v.city_id
        LEFT JOIN drivers d ON d.id = v.driver_id
      """)

    docs = [
      {8, "registration", "الاستمارة", "Registration"},
      {9, "insurance", "التأمين", "Insurance"},
      {10, "inspection", "الفحص الدوري", "Periodic inspection"}
    ]

    Enum.reduce(rows, 0, fn row, acc ->
      Enum.reduce(docs, acc, fn {idx, key, ar, en}, acc2 ->
        expiry = Enum.at(row, idx - 1)
        days = expiry && Date.diff(expiry, today)

        stage =
          cond do
            days in 16..30 -> 30
            days in 0..15 -> 15
            true -> nil
          end

        if stage do
          [vid, vnum, plate, pname, pcode, city_ar, city_en | _] = row
          dedupe = "expiry:#{vid}:#{key}:#{stage}:#{expiry}"
          before = count_key(tenant, dedupe)

          body_ar =
            "المركبة #{vnum} (#{plate}) — المشروع #{pname} #{pcode} — #{city_ar} — #{ar} تنتهي #{expiry} (متبقي #{days} يوم)"

          body_en =
            "Vehicle #{vnum} (#{plate}) — Project #{pname} #{pcode} — #{city_en} — #{en} expires #{expiry} (#{days} days left)"

          notify(tenant, %{
            event_type: "document_expiry",
            audience: "maintenance",
            title_ar: "تنبيه انتهاء #{ar} خلال #{stage} يومًا",
            title_en: "#{en} expiry alert (#{stage} days)",
            body_ar: body_ar,
            body_en: body_en,
            related_type: "vehicle",
            related_id: vid,
            vehicle_id: vid,
            dedupe_key: dedupe
          })

          if before == 0 do
            dispatch(
              tenant,
              "document_expiry",
              "تنبيه انتهاء #{ar}",
              "#{en} expiry alert",
              body_ar,
              body_en,
              %{
                driver_mobile: Enum.at(row, 11),
                project_email: Enum.at(row, 12),
                project_mobile: Enum.at(row, 13)
              },
              dedupe
            )

            acc2 + 1
          else
            acc2
          end
        else
          acc2
        end
      end)
    end)
  rescue
    e ->
      Logger.warning("scan_expiry failed: #{Exception.message(e)}")
      0
  end

  defp count_key(tenant, key) do
    case q(tenant, "SELECT count(*) FROM notifications WHERE dedupe_key=$1", [key]) do
      [[n]] -> n
      _ -> 0
    end
  end

  # ---------- external dispatch (email / WhatsApp) ----------
  defp dispatch(tenant, event, ta, te, body_ar, body_en, context, dedupe \\ nil) do
    s = settings(tenant)
    ar? = s.locale != "en"
    subject = if ar?, do: ta, else: te
    body = if ar?, do: body_ar, else: body_en

    if s.email_enabled do
      recipients =
        (split(s.maintenance_emails) ++ List.wrap(Map.get(context, :project_email)))
        |> Enum.reject(&blank?/1)
        |> Enum.uniq()

      for r <- recipients, do: enqueue_delivery(tenant, "email", event, r, subject, body, dedupe)
    end

    if s.whatsapp_enabled do
      numbers =
        (split(s.whatsapp_maintenance_numbers) ++
           [Map.get(context, :driver_mobile), Map.get(context, :project_mobile)])
        |> Enum.reject(&blank?/1)
        |> Enum.uniq()

      numbers
      |> Enum.map(&normalize_phone/1)
      |> Enum.reject(&blank?/1)
      |> Enum.uniq()
      |> Enum.each(&enqueue_delivery(tenant, "whatsapp", event, &1, subject, body, dedupe))
    end

    :ok
  rescue
    e ->
      Logger.warning("dispatch failed: #{Exception.message(e)}")
      :error
  end

  defp enqueue_delivery(tenant, channel, event, recipient, subject, body, dedupe, queue? \\ true) do
    key = dedupe && "#{channel}:#{dedupe}:#{recipient}"

    rows =
      q(
        tenant,
        """
          INSERT INTO notification_deliveries (channel, event_type, recipient, subject, body, dedupe_key)
          VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT (dedupe_key) DO NOTHING RETURNING id::text
        """,
        [channel, event, recipient, subject, body, key]
      )

    case rows do
      [[id]] ->
        worker =
          if channel == "email",
            do: Fleetms.Workers.EmailDeliveryWorker,
            else: Fleetms.Workers.WhatsAppDeliveryWorker

        if queue?, do: %{tenant: tenant, delivery_id: id} |> worker.new() |> Oban.insert()
        {:ok, id}

      _ ->
        :ok
    end
  end

  @doc """
  Admin-only WhatsApp test: queues and immediately attempts one delivery to
  each configured maintenance recipient, returning per-recipient results so
  the settings page can show success/failure (also recorded in delivery log).
  """
  def send_test_whatsapp(tenant, actor) do
    cond do
      not Roles.company_admin?(actor && actor.roles) ->
        {:error, :forbidden}

      true ->
        s = settings(tenant)

        recipients =
          s.whatsapp_maintenance_numbers
          |> split()
          |> Enum.map(&normalize_phone/1)
          |> Enum.reject(&blank?/1)
          |> Enum.uniq()

        if recipients == [] do
          {:error, :no_recipients}
        else
          ar? = s.locale != "en"
          subject = if ar?, do: "رسالة اختبار واتساب", else: "WhatsApp test message"

          body =
            if ar?,
              do:
                "هذه رسالة اختبار من نظام إدارة أسطول سيكلي السعودية. إذا وصلتك، فإشعارات واتساب تعمل.",
              else:
                "This is a test message from the Saudi Sicli fleet system. If you received it, WhatsApp notifications are working."

          results =
            Enum.map(recipients, fn recipient ->
              case enqueue_delivery(
                     tenant,
                     "whatsapp",
                     "whatsapp_test",
                     recipient,
                     subject,
                     body,
                     nil,
                     false
                   ) do
                {:ok, id} ->
                  Fleetms.Workers.WhatsAppDeliveryWorker.perform_delivery(tenant, id)
                  d = delivery(tenant, id)

                  %{
                    recipient: recipient,
                    status: d && d.status,
                    error: d && d.error
                  }

                _ ->
                  %{recipient: recipient, status: "failed", error: "queue_failed"}
              end
            end)

          audit(tenant, actor, "whatsapp_test_sent", "settings", "1", nil, %{
            "recipients" => recipients,
            "statuses" => Enum.map(results, & &1.status)
          })

          {:ok, results}
        end
    end
  rescue
    e ->
      Logger.warning("send_test_whatsapp failed: #{Exception.message(e)}")
      {:error, :failed}
  end

  def delivery(tenant, id) do
    case q(
           tenant,
           "SELECT id::text, channel, event_type, recipient, subject, body, status, error FROM notification_deliveries WHERE id=$1",
           [uuid(id)]
         ) do
      [[id, ch, ev, r, subj, body, status, error]] ->
        %{
          id: id,
          channel: ch,
          event_type: ev,
          recipient: r,
          subject: subj,
          body: body,
          status: status,
          error: error
        }

      _ ->
        nil
    end
  end

  def mark_delivery(tenant, id, status, error \\ nil) do
    exec(
      tenant,
      "UPDATE notification_deliveries SET status=$2, error=$3, sent_at=CASE WHEN $2='sent' THEN now() ELSE sent_at END WHERE id=$1",
      [uuid(id), status, error]
    )
  end

  def deliveries(tenant, actor, limit \\ 100) do
    if Roles.company_admin?(actor && actor.roles) do
      rows =
        q(
          tenant,
          "SELECT id::text, channel, event_type, recipient, status, error, inserted_at FROM notification_deliveries ORDER BY inserted_at DESC LIMIT $1",
          [limit]
        )

      Enum.map(rows, fn [id, ch, ev, r, st, err, ins] ->
        %{
          id: id,
          channel: ch,
          event_type: ev,
          recipient: r,
          status: st,
          error: err,
          inserted_at: ins
        }
      end)
    else
      []
    end
  end

  # ---------- helpers ----------
  defp q(tenant, sql, params \\ []) do
    case Ecto.Adapters.SQL.query(
           Fleetms.Repo,
           String.replace(sql, "FROM notifications", "FROM \"#{tenant}\".notifications")
           |> prefix_tables(tenant),
           params
         ) do
      {:ok, %{rows: rows}} -> rows
      _ -> []
    end
  rescue
    _ -> []
  end

  defp exec(tenant, sql, params) do
    Ecto.Adapters.SQL.query(Fleetms.Repo, prefix_tables(sql, tenant), params)
  end

  # Prefix bare tenant table names; public tables (users) stay unprefixed.
  defp prefix_tables(sql, tenant) do
    Enum.reduce(
      ~w(notification_settings notifications notification_deliveries audit_logs vehicles projects cities drivers),
      sql,
      fn t, acc ->
        acc
        |> String.replace(~r/(?<!")\bFROM #{t}\b/, "FROM \"#{tenant}\".#{t}")
        |> String.replace(~r/(?<!")\bJOIN #{t}\b/, "JOIN \"#{tenant}\".#{t}")
        |> String.replace(~r/(?<!")\bINTO #{t}\b/, "INTO \"#{tenant}\".#{t}")
        |> String.replace(~r/(?<!")\bUPDATE #{t}\b/, "UPDATE \"#{tenant}\".#{t}")
      end
    )
  end

  defp uuid(nil), do: nil

  defp uuid(v) do
    case Ecto.UUID.dump(to_string(v)) do
      {:ok, bin} -> bin
      _ -> nil
    end
  end

  defp json(nil), do: nil
  defp json(v), do: Jason.encode!(v)
  defp blank(v), do: if(blank?(v), do: nil, else: String.trim(to_string(v)))
  defp blank?(v), do: v in [nil, ""] or (is_binary(v) and String.trim(v) == "")
  defp truthy(v), do: v in [true, "true", "on", "1"]
  defp split(nil), do: []
  defp split(s), do: s |> String.split([",", ";", "\n"], trim: true) |> Enum.map(&String.trim/1)
  defp date(nil), do: nil
  defp date(""), do: nil

  defp date(s) do
    case Date.from_iso8601(s) do
      {:ok, d} -> d
      _ -> nil
    end
  end

  @doc """
  Normalize a phone number for the WhatsApp Cloud API (digits, country code,
  no plus). Saudi local mobiles (05xxxxxxxx, 5xxxxxxxx) become 9665xxxxxxxx;
  +966 / 00966 / 9660xxxxxxxx are cleaned; other international numbers are
  preserved as digits.
  """
  def normalize_phone(n) do
    digits =
      n
      |> to_string()
      |> String.replace(~r/[٠-٩]/u, fn <<c::utf8>> -> Integer.to_string(c - 0x660) end)
      |> String.replace(~r/[^\d]/, "")

    cond do
      String.starts_with?(digits, "00") -> String.slice(digits, 2..-1//1)
      Regex.match?(~r/^9660\d{9}$/, digits) -> "966" <> String.slice(digits, 4..-1//1)
      Regex.match?(~r/^05\d{8}$/, digits) -> "966" <> String.slice(digits, 1..-1//1)
      Regex.match?(~r/^5\d{8}$/, digits) -> "966" <> digits
      true -> digits
    end
  end
end
