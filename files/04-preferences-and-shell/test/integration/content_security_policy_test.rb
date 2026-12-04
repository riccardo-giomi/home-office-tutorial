require "test_helper"

class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  def nonce = response.headers["Content-Security-Policy"][/nonce-([\w+\/=]+)/, 1]

  it "sends a strict policy with a nonce and no inline allowance" do
    get new_session_path
    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "default-src 'self'"
    assert_includes policy, "frame-ancestors 'none'"
    assert_includes policy, "object-src 'none'"
    refute_includes policy, "unsafe-inline"
    refute_includes policy, "unsafe-eval"
    assert_match(/script-src 'self' 'nonce-[\w+\/=]+'/, policy)
  end

  it "uses a new nonce for every request, on the script tags as well" do
    get new_session_path
    first = nonce
    assert_select "script[nonce='#{first}']"
    get new_session_path
    refute_equal first, nonce
  end
end
