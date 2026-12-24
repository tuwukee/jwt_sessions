class User < ApplicationRecord
  has_secure_password

  # never render the password digest
  def as_json(options = {})
    super({ except: [:password_digest] }.merge(options))
  end
end
