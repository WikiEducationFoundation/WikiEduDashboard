# frozen_string_literal: true

require 'rails_helper'

# Checks the screen reader helpers themselves, on a static page.
# Run with bin/screen-reader-spec; other runs leave it out.
describe 'Screen reader spec helpers', type: :feature, js: true, screen_reader: true do
  let(:static_page) { 'data:text/html,<p>One two three.</p><button>Close</button>' }

  it 'stops waiting for speech when time is frozen' do
    visit static_page
    move_screen_reader_to('p')
    freeze_time do
      spoken = screen_reader_command('CaretNavigator', 'NextWord', limit: 3)
      expect(spoken.map(&:strip)).to eq(['One'])
    end
  end

  it 'does not read out the automated test software infobar' do
    spoken = screen_reader_speech_during { visit static_page }
    expect(spoken.join(' ')).not_to include('automated test software')
  end

  it 'presses keys so that Orca hears them' do
    visit static_page
    screen_reader_settle
    expect(press('Tab').map(&:strip)).to include('Close')
  end
end
