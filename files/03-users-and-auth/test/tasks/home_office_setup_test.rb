require "test_helper"
require "rake"

describe "home_office:setup" do
  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?("home_office:setup")
    Rake::Task["home_office:setup"].reenable
    User.delete_all
  end

  it "creates the administrator from the argument and the environment" do
    ENV["HOME_OFFICE_ADMIN_PASSWORD"] = "a long enough password"
    capture_io { Rake::Task["home_office:setup"].invoke("boss@example.com") }
    _(User.admin.pluck(:email_address)).must_equal ["boss@example.com"]
  ensure
    ENV.delete("HOME_OFFICE_ADMIN_PASSWORD")
  end
end
