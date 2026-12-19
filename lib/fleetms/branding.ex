defmodule Fleetms.Branding do
  @moduledoc """
  Saudi Sicli company branding.

  To use the official company logo, drop it at
  `priv/static/images/company-logo.svg` (single replaceable file) and
  redeploy. Until then an elegant text fallback is shown.
  """

  @company_name_en "Saudi Sicli"
  @company_name_ar "سيكلي السعودية"
  @credit_en "Designed and Developed by Engineer Hussain Bashaik"
  @credit_ar "تم تصميم وتطوير هذا التطبيق بواسطة المهندس حسين باشيخ"
  @logo_path "/images/company-logo.svg"

  def company_name("ar"), do: @company_name_ar
  def company_name(_locale), do: @company_name_en
  def company_name_en, do: @company_name_en
  def company_name_ar, do: @company_name_ar

  def default_credit("ar"), do: @credit_ar
  def default_credit(_locale), do: @credit_en
  def default_credit_en, do: @credit_en
  def default_credit_ar, do: @credit_ar

  def logo_path, do: @logo_path

  def logo_available? do
    :fleetms
    |> Application.app_dir("priv/static/images/company-logo.svg")
    |> File.exists?()
  end

  @doc "Developer credit for an organization (admin-editable), falling back to defaults."
  def credit(organization, locale)

  def credit(%{developer_credit_ar: credit}, "ar") when is_binary(credit) and credit != "",
    do: credit

  def credit(%{developer_credit_en: credit}, locale)
      when is_binary(credit) and credit != "" and locale != "ar",
      do: credit

  def credit(_organization, locale), do: default_credit(locale)
end
