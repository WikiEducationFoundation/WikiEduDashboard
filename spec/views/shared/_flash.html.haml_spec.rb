# frozen_string_literal: true

require 'rails_helper'

describe 'shared/_flash', type: :view do
  let(:payload) { '<img src=x onerror=alert(1)>' }

  it 'escapes markup in a notice' do
    flash[:notice] = "\"#{payload}\" has been removed"
    render
    expect(rendered).not_to include(payload)
    expect(rendered).to include('&lt;img src=x onerror=alert(1)&gt;')
  end

  it 'renders a link to the download path after login' do
    flash[:download_path] = '/ungreeted'
    render
    expect(rendered).to have_link(I18n.t('error.download_here'), href: '/ungreeted')
  end

  it 'escapes markup in the download path' do
    flash[:download_path] = "/data.csv\"><script>alert(1)</script>"
    render
    expect(rendered).not_to include('<script>')
  end
end
