# Logs a user in through the real login form in a request spec. Factory users
# all have the password 'password'. Required explicitly by the specs that use
# it; rails_helper does not load spec/support.
module RequestLogin
  def log_in(user, password: 'password')
    post user_session_path, params: { user_session: { email: user.email, password: password } }
  end
end
