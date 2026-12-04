module PreferencesHelper
  def automatic_choice = [t("preferences.automatic"), ""]

  def locale_choices
    [automatic_choice] + I18n.available_locales.map { |locale| [t("preferences.locales.#{locale}"), locale.to_s] }
  end

  def date_format_choices
    [automatic_choice] + User::Preferences::DATE_FORMATS.map { |format| [t("preferences.date_formats.#{format}"), format] }
  end

  def time_format_choices
    [automatic_choice] + User::Preferences::TIME_FORMATS.map { |format| [t("preferences.time_formats.#{format}"), format] }
  end

  def theme_choices
    [automatic_choice] + User::Preferences::THEMES.map { |theme| [t("preferences.themes.#{theme}"), theme] }
  end

  # date.day_names starts on Sunday, matching first_weekday 0
  def weekday_choices
    [automatic_choice] + t("date.day_names").each_with_index.map { |name, index| [name.capitalize, index] }
  end

  def time_zone_choices
    [automatic_choice] + ActiveSupport::TimeZone.all.map { |zone| [zone.to_s, zone.tzinfo.name] }.uniq(&:last)
  end

  def first_weekday_name = t("date.day_names")[effective_preferences.first_weekday].capitalize
end
