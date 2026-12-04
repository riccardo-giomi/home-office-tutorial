require "axe/api"
require "axe/core"

module AxeAssertions
  # Axe::API::A11yCheck does not load with RubyGems 4 (it passes
  # Gem::Deprecate#deprecate two arguments, not four), so call the core
  # directly.
  def assert_accessible(page = self.page)
    result = Axe::Core.new(page).call(Axe::API::Run.new)
    assert result.passed?, result.failure_message
  end
end
