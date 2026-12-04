# Raises at boot if HOME_OFFICE_CATCH_UP has an unknown value, instead of on a
# later request.
Rails.application.config.after_initialize { Planner::CatchUp.mode }
