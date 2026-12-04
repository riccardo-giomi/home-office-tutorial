require "test_helper"

describe Core::Setup::Runner do
  it "runs the steps in order and prints each title and result" do
    step = ->(name) { Struct.new(:title) { define_method(:call) { |_context| "done #{name}" } }.new(name) }
    output = StringIO.new
    Core::Setup::Runner.new(steps: [step.call("one"), step.call("two")], output:, env: {}).call
    lines = output.string.lines.map(&:strip)
    _(lines.grep(/one|two/)).must_equal [I18n.t("core.setup.running", title: "one"), "done one", I18n.t("core.setup.running", title: "two"), "done two"]
  end
end
