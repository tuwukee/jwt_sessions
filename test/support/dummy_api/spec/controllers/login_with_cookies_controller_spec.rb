# frozen_string_literal: true

describe LoginWithCookiesController do
  let(:password) { 'password123' }
  let!(:user) { create(:user) }

  describe 'POST #create' do
    context 'success' do
      before { post :create, params: { email: user.email, password: password } }

      it do
        expect(response).to be_successful
        expect(response_json.keys.sort).to eq ['csrf']
        expect(response.cookies.keys.sort).to eq ['jwt_access', 'jwt_refresh']
      end
    end
  end

  describe 'POST #create failure' do
    it 'with an unknown email' do
      post :create, params: { email: 'unknown@example.com', password: password }
      expect(response.code).to eq '401'
    end

    it 'with a wrong password' do
      post :create, params: { email: user.email, password: 'wrong-password' }
      expect(response.code).to eq '401'
    end
  end
end
