# frozen_string_literal: true

require File.expand_path '../spec_helper.rb', __FILE__

describe 'Sinatra Application' do
  LOGIN_KEYS = %w[access access_expires_at csrf refresh refresh_expires_at].freeze
  REFRESH_KEYS = %w[access access_expires_at csrf].freeze

  def json(body)
    JSON.parse(body) rescue {}
  end

  it 'home page' do
    get '/'
    expect(last_response).to be_ok
  end

  it 'allows to log in' do
    post '/api/v1/login', format: :json
    expect(last_response).to be_ok
    expect(json(last_response.body).keys.sort).to eq LOGIN_KEYS
  end

  context 'allows to refresh by cookies and headers' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by headers' do
      clear_cookies
      refresh_token = json(last_response.body)['refresh']
      header JWTSessions.refresh_header.downcase.gsub(/\s+/,'_').upcase, refresh_token
      post '/api/v1/refresh', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by cookies' do
      refresh_token = json(last_response.body)['refresh']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.refresh_cookie}=#{refresh_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'allows to refresh by cookies only' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by cookies' do
      refresh_token = json(last_response.body)['refresh']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.refresh_cookie}=#{refresh_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_cookies', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by headers' do
      clear_cookies
      refresh_token = json(last_response.body)['refresh']
      header JWTSessions.refresh_header.downcase.gsub(/\s+/,'_').upcase, refresh_token
      post '/api/v1/refresh_by_cookies', format: :json
      expect(last_response).to_not be_ok
      expect(json(last_response.body)['error']).to eq 'Unauthorized'
    end
  end

  context 'allows to refresh by headers only' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by cookies' do
      refresh_token = json(last_response.body)['refresh']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.refresh_cookie}=#{refresh_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_headers', format: :json
      expect(last_response).to_not be_ok
      expect(json(last_response.body)['error']).to eq 'Unauthorized'
    end

    it 'refreshes by headers' do
      clear_cookies
      refresh_token = json(last_response.body)['refresh']
      header JWTSessions.refresh_header.downcase.gsub(/\s+/,'_').upcase, refresh_token
      post '/api/v1/refresh_by_headers', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'allows to refresh with namespace' do
    before { post '/api/v1/login_namespaced', format: :json }

    it 'refreshes by headers' do
      clear_cookies
      refresh_token = json(last_response.body)['refresh']
      header JWTSessions.refresh_header.downcase.gsub(/\s+/,'_').upcase, refresh_token
      post '/api/v1/refresh_namespaced', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by cookies' do
      refresh_token = json(last_response.body)['refresh']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.refresh_cookie}=#{refresh_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_namespaced', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'allows to refresh by access token by cookies and headers' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by headers' do
      clear_cookies
      access_token = json(last_response.body)['access']
      header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
      post '/api/v1/refresh_by_access', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by cookies' do
      access_token = json(last_response.body)['access']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_access', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'allows to refresh by access token by cookies only' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by cookies' do
      access_token = json(last_response.body)['access']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_access_by_cookies', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by headers' do
      clear_cookies
      access_token = json(last_response.body)['access']
      header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
      post '/api/v1/refresh_by_access_by_cookies', format: :json
      expect(last_response).to_not be_ok
      expect(json(last_response.body)['error']).to eq 'Unauthorized'
    end
  end

  context 'allows to refresh by access token by headers only' do
    before { post '/api/v1/login', format: :json }

    it 'refreshes by cookies' do
      access_token = json(last_response.body)['access']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_access_by_headers', format: :json
      expect(last_response).to_not be_ok
      expect(json(last_response.body)['error']).to eq 'Unauthorized'
    end

    it 'refreshes by headers' do
      clear_cookies
      access_token = json(last_response.body)['access']
      header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
      post '/api/v1/refresh_by_access_by_headers', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'allows to refresh by access token with namespace' do
    before { post '/api/v1/login_namespaced_with_refresh_by_access_allowed', format: :json }

    it 'refreshes by headers' do
      clear_cookies
      access_token = json(last_response.body)['access']
      header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
      post '/api/v1/refresh_by_access_namespaced', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end

    it 'refreshes by cookies' do
      access_token = json(last_response.body)['access']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token
      post '/api/v1/refresh_by_access_namespaced', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body).keys.sort).to eq REFRESH_KEYS
    end
  end

  context 'rejects an access token which was already used for a refresh' do
    def send_access_header(access_token)
      clear_cookies
      header JWTSessions.access_header.downcase.gsub(/\s+/, '_').upcase, access_token
    end

    def send_access_cookie(access_token, csrf_token)
      header JWTSessions.access_header.downcase.gsub(/\s+/, '_').upcase, nil
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/, '_').upcase, csrf_token
    end

    def expect_unauthorized
      expect(last_response.status).to eq 401
      expect(json(last_response.body)['error']).to eq 'Unauthorized'
    end

    before do
      post '/api/v1/login', format: :json
      @login = json(last_response.body)
    end

    it 'by headers' do
      send_access_header(@login['access'])
      post '/api/v1/refresh_by_access_by_headers', format: :json
      expect(last_response).to be_ok

      send_access_header(@login['access'])
      post '/api/v1/refresh_by_access_by_headers', format: :json
      expect_unauthorized
    end

    it 'by cookies, also with the new CSRF token' do
      send_access_cookie(@login['access'], @login['csrf'])
      post '/api/v1/refresh_by_access_by_cookies', format: :json
      expect(last_response).to be_ok
      csrf_token = json(last_response.body)['csrf']

      send_access_cookie(@login['access'], csrf_token)
      post '/api/v1/refresh_by_access_by_cookies', format: :json
      expect_unauthorized
    end

    it 'refreshed by cookies, replayed by headers' do
      send_access_cookie(@login['access'], @login['csrf'])
      post '/api/v1/refresh_by_access', format: :json
      expect(last_response).to be_ok

      send_access_header(@login['access'])
      post '/api/v1/refresh_by_access', format: :json
      expect_unauthorized
    end

    it 'with namespace' do
      post '/api/v1/login_namespaced_with_refresh_by_access_allowed', format: :json
      login = json(last_response.body)

      send_access_header(login['access'])
      post '/api/v1/refresh_by_access_namespaced', format: :json
      expect(last_response).to be_ok

      send_access_header(login['access'])
      post '/api/v1/refresh_by_access_namespaced', format: :json
      expect_unauthorized
    end

    it 'payload without authorization still decodes it' do
      send_access_header(@login['access'])
      post '/api/v1/refresh_by_access_by_headers', format: :json
      expect(last_response).to be_ok

      send_access_header(@login['access'])
      get '/api/v1/payload', format: :json
      expect_unauthorized

      send_access_header(@login['access'])
      get '/api/v1/payload_without_authorize', format: :json
      expect(last_response).to be_ok
      expect(json(last_response.body)['key']).to eq 'big access value'
    end
  end

  context 'allows accessing by cookies or headers' do
    before { post '/api/v1/login', format: :json }

    it 'has access to the payload by header' do
      access_token = json(last_response.body)['access']
      header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token

      get '/api/v1/payload_without_authorize', format: :json

      expect(last_response).to be_ok
      expect(json(last_response.body)['key']).to eq 'big access value'
    end

    it 'has access to the payload by cookie' do
      access_token = json(last_response.body)['access']
      csrf_token = json(last_response.body)['csrf']
      set_cookie "#{JWTSessions.access_cookie}=#{access_token}"
      header JWTSessions.csrf_header.downcase.gsub(/\s+/,'_').upcase, csrf_token

      get '/api/v1/payload_without_authorize', format: :json

      expect(last_response).to be_ok
      expect(json(last_response.body)['key']).to eq 'big access value'
    end
  end

  it 'does not raise error when accessing payload' do
    get '/api/v1/payload_without_authorize', format: :json

    expect(last_response).to be_ok
    expect(json(last_response.body)['key']).to be_nil
  end

  it 'allows to access' do
    post '/api/v1/login', format: :json
    expect(last_response).to be_ok
    access_token = json(last_response.body)['access']
    header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
    get '/api/v1/payload', format: :json
    expect(last_response).to be_ok
    expect(json(last_response.body)['key']).to eq 'big access value'
  end

  it 'allows to access with refreshed token' do
    post '/api/v1/login', format: :json
    expect(last_response).to be_ok
    refresh_token = json(last_response.body)['refresh']
    header JWTSessions.refresh_header.downcase.gsub(/\s+/,'_').upcase, refresh_token
    post '/api/v1/refresh', format: :json
    expect(last_response).to be_ok
    access_token = json(last_response.body)['access']
    header JWTSessions.access_header.downcase.gsub(/\s+/,'_').upcase, access_token
    get '/api/v1/payload', format: :json
    expect(last_response).to be_ok
    expect(json(last_response.body)['key']).to eq 'reloaded access value'
  end
end
