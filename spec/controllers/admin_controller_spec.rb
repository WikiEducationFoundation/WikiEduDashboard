# frozen_string_literal: true

require 'rails_helper'

describe AdminController, type: :request do
  let(:admin) { create(:admin) }
  let(:user) { create(:user) }

  describe '#index' do
    it 'renders for admins' do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      get '/admin'
      expect(response.status).to eq(200)
    end

    it 'links to experiment opt-out pages on the Wiki Education Dashboard' do
      allow(Features).to receive(:wiki_ed?).and_return(true)
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      get '/admin'
      expect(response.body).to include('/student_opt_out')
    end

    it 'omits experiment opt-out links on Programs & Events' do
      allow(Features).to receive(:wiki_ed?).and_return(false)
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      get '/admin'
      expect(response.body).not_to include('/student_opt_out')
    end

    it 'shows the account requests count only when there are requests' do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      summary = -> { Capybara.string(response.body).find('.admin-summary') }
      get '/admin'
      expect(summary.call).not_to have_link(href: '/requested_accounts')

      create(:requested_account, email: 'new.editor@example.edu')
      get '/admin'
      expect(summary.call).to have_link('Requested Accounts: 1', href: '/requested_accounts')
    end

    it 'redirects for non-admins' do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(user)
      get '/admin'
      expect(response).to redirect_to(root_path)
    end
  end
end
