require "test_helper"

class LookbookTest < ActionDispatch::IntegrationTest
  it "is not mounted in test" do
    get "/lookbook"
    assert_response :not_found
  end
end
