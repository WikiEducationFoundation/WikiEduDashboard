# frozen_string_literal: true

require 'rails_helper'

# Checks the screen reader helpers themselves, on a static page.
# Run with bin/screen-reader-spec; other runs leave it out.
describe 'Screen reader spec helpers', type: :feature, js: true, screen_reader: true do
  let(:static_page) { 'data:text/html,<p>One two three.</p>' }

  it 'stops waiting for speech when time is frozen' do
    visit static_page
    move_screen_reader_to('p')
    freeze_time do
      spoken = screen_reader_command('CaretNavigator', 'NextWord', limit: 3)
      expect(spoken.map(&:strip)).to eq(['One'])
    end
  end
end
