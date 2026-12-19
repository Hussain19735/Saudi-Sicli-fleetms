defmodule FleetmsWeb.FriendlyErrors do
  @moduledoc """
  Turns Ash/Ecto errors into short, friendly messages in the current
  locale (Arabic/English). Never leaks stack traces or raw technical text.
  """
  use Gettext, backend: FleetmsWeb.Gettext

  @labels %{
    project_code: "Project number",
    employee_number: "Employee number",
    invoice_number: "Invoice number",
    name_en: "City name (English)",
    name_ar: "City name (Arabic)",
    vehicle_number: "Vehicle number",
    license_plate: "Plate number",
    name: "Name",
    email: "Email",
    mobile: "Mobile number",
    phone: "Phone number",
    title: "Title",
    description: "Description"
  }

  @doc "Friendly message for an error, optionally with submitted params for values."
  def message(error, params \\ %{})

  def message(error, params) do
    errors = collect(error)

    cond do
      Enum.any?(errors, &forbidden?/1) ->
        gettext("You do not have permission to do this")

      errors != [] ->
        errors
        |> Enum.map(&friendly(&1, params))
        |> Enum.uniq()
        |> Enum.join(" · ")

      true ->
        gettext("Could not save. Please check the data and try again")
    end
  rescue
    _ -> gettext("Could not save. Please check the data and try again")
  end

  defp collect(%{errors: errors}) when is_list(errors), do: Enum.flat_map(errors, &collect/1)
  defp collect(error), do: [error]

  defp forbidden?(error) do
    error.__struct__ |> to_string() |> String.contains?("Forbidden")
  rescue
    _ -> false
  end

  defp friendly(error, params) do
    field = Map.get(error, :field)
    raw = (Map.get(error, :message) || "") |> to_string()
    label = label(field)
    value = value_for(field, params)

    cond do
      duplicate?(raw) and value not in [nil, ""] ->
        gettext("%{field} %{value} is already in use. Please choose another one",
          field: label,
          value: value
        )

      duplicate?(raw) ->
        gettext("%{field} is already in use. Please choose another one", field: label)

      String.contains?(String.downcase(raw), "is required") or
          String.contains?(String.downcase(raw), "must be present") ->
        gettext("%{field} is required", field: label)

      String.contains?(String.downcase(raw), "invalid") ->
        gettext("%{field} is not valid. Please check it", field: label)

      true ->
        gettext("Could not save. Please check the data and try again")
    end
  end

  defp duplicate?(raw) do
    down = String.downcase(raw)

    String.contains?(down, "already been taken") or
      String.contains?(down, "already exists") or
      String.contains?(down, "unique") or
      String.contains?(down, "duplicate")
  end

  defp label(nil), do: gettext("This value")

  defp label(field) do
    case Map.get(@labels, field) do
      nil -> gettext("This value")
      msgid -> Gettext.gettext(FleetmsWeb.Gettext, msgid)
    end
  end

  defp value_for(nil, _params), do: nil

  defp value_for(field, params) do
    Map.get(params || %{}, to_string(field)) || Map.get(params || %{}, field)
  end
end
