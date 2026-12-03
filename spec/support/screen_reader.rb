# frozen_string_literal: true

require 'cgi'
require 'open3'

# Screen reader specs: examples tagged `:screen_reader` run in Chrome with Orca
# listening, and can drive Orca and the keyboard and check what Orca says.
#
#   it 'announces the highlighted run', :screen_reader do
#     visit ...
#     move_screen_reader_to('.parsed-article p')
#     expect(screen_reader_say_all).to include('Edited by Ragesoss')
#   end
#
#   it 'announces the close button', :screen_reader do
#     visit ...
#     expect(press('Tab')).to include('Close')
#   end
#
# They run only under bin/screen-reader-spec, which starts Orca and sets
# ORCA_DEBUG_LOG; every other run leaves them out.
#
# What Orca says is read from its debug log: each utterance it hands to
# speech-dispatcher, in order. Helpers return those utterances as an array of
# strings, roles and states included ("link", "heading 1", "leaving panel.").
module ScreenReaderHelpers
  ORCA_SERVICE = 'org.gnome.Orca1.Service'
  # Speech goes to speech-dispatcher as a plain string followed by its own SSML
  # echo, or (during Say All) as SSML alone.
  SPEECH_LINE = /SPEECH DISPATCHER: Speaking '(.*)'( as string)?\s*$/
  QUIET_SECONDS = 0.6

  def screen_reader_next_line
    screen_reader_command('CaretNavigator', 'NextLine')
  end

  def screen_reader_next_word
    screen_reader_command('CaretNavigator', 'NextWord')
  end

  # Reads from the current position to the end of the page.
  def screen_reader_say_all
    screen_reader_command('SayAllPresenter', 'SayAll', until_logged: 'Stopped Say All', limit: 90)
  end

  # Puts the screen reader's reading position at the start of the first element
  # matching `selector`, the way a user's caret would land there.
  def move_screen_reader_to(selector)
    # Orca ignores caret moves that follow its own navigation commands until some
    # other input arrives; a bare Shift press is that input.
    system('xdotool', 'key', 'shift', exception: true)
    offset = File.size(orca_log)
    # Collapsing the selection to where it already is fires no event, so it goes
    # via the top of the page.
    page.execute_script(<<~JS, selector)
      document.activeElement.blur();
      const selection = window.getSelection();
      selection.collapse(document.body, 0);
      setTimeout(() => selection.collapse(document.querySelector(arguments[0]), 0), 300);
    JS
    sleep 0.4
    screen_reader_speech_since(offset)
  end

  # Presses keys the way a user does: real X key events into the focused window.
  # WebDriver's send_keys bypasses the X server, so Orca never hears those keys;
  # it hears these, and echoes them and handles focus mode as it would for a user.
  # `keys` are xdotool names: 'Tab', 'shift+Tab', 'ctrl+k', 'Escape', 'Down'.
  # Returns what Orca said in response, key echo included.
  def press(*keys, limit: 10)
    screen_reader_speech_during(limit:) do
      system('xdotool', 'key', '--delay', '80', *keys, exception: true)
    end
  end

  # Types literal text with real X key events. Returns what Orca said.
  def type_text(text, limit: 10)
    screen_reader_speech_during(limit:) do
      system('xdotool', 'type', '--delay', '60', text, exception: true)
    end
  end

  # Runs the block (a click, a key press) and returns what Orca said in response.
  def screen_reader_speech_during(until_logged: nil, limit: 10)
    offset = File.size(orca_log)
    yield
    screen_reader_speech_since(offset, until_logged:, limit:)
  end

  # Waits for speech to stop and discards it, so that what the next helper
  # returns is only what the next action caused.
  def screen_reader_settle(limit: 10)
    screen_reader_speech_since(File.size(orca_log), limit:)
  end

  # Runs one of Orca's D-Bus commands and returns what Orca said in response.
  def screen_reader_command(orca_module, command, until_logged: nil, limit: 10)
    screen_reader_speech_during(until_logged:, limit:) do
      output, status = Open3.capture2e(
        'gdbus', 'call', '--session', '-d', ORCA_SERVICE,
        '-o', "/org/gnome/Orca1/Service/#{orca_module}",
        '-m', "org.gnome.Orca1.#{orca_module}.#{command}", 'true'
      )
      raise "Orca #{orca_module}.#{command} failed: #{output}" unless status.success?
    end
  end

  # Waits until the log has been quiet for a moment (or, given `until_logged`, until
  # that text appears), then returns the utterances logged after `offset`.
  def screen_reader_speech_since(offset, until_logged: nil, limit: 10)
    deadline = now + limit
    size = File.size(orca_log)
    changed_at = now
    while now < deadline
      break if until_logged ? orca_log_since(offset).include?(until_logged) : quiet?(changed_at)
      if File.size(orca_log) != size
        size = File.size(orca_log)
        changed_at = now
      end
      sleep 0.1
    end
    utterances(orca_log_since(offset))
  end

  private

  # A monotonic clock, which travel_to and freeze_time don't stop; with a
  # stopped clock, waiting for speech would never end.
  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def orca_log
    ENV.fetch('ORCA_DEBUG_LOG')
  end

  def orca_log_since(offset)
    File.binread(orca_log)[offset..].force_encoding('UTF-8').scrub
  end

  def quiet?(changed_at)
    now - changed_at > QUIET_SECONDS
  end

  def utterances(log)
    spoken = []
    plain_text = nil
    log.scan(SPEECH_LINE).each do |logged, as_string|
      text = as_string ? logged : CGI.unescapeHTML(logged.gsub(/<[^>]+>/, ''))
      # Skip the SSML echo of the plain string just before it, and the second
      # copy of a key echo, which is logged twice as a plain string.
      spoken << text unless plain_text&.strip == text.strip
      plain_text = as_string ? text : nil
    end
    spoken
  end
end

Capybara.register_driver :screen_reader do |app|
  # --force-renderer-accessibility exposes the page to Orca from the start;
  # --password-store=basic keeps a keyring prompt from taking focus. The window
  # fits inside bin/screen-reader-spec's 1280x1024 virtual display.
  args = %w[no-sandbox disable-gpu --window-size=1200,1000 --window-position=0,0 --lang=en
            --force-renderer-accessibility --password-store=basic]
  options = Selenium::WebDriver::Chrome::Options.new(args:)
  options.add_preference('intl.accept_languages', 'en-US,en')
  # No "Chrome is being controlled by automated test software" infobar for Orca
  # to read out. (add_option('excludeSwitches', ...) fails W3C validation.)
  options.exclude_switches << 'enable-automation'
  Capybara::Selenium::Driver.new(app, browser: :chrome, options:)
end

RSpec.configure do |config|
  config.filter_run_excluding :screen_reader unless ENV['ORCA_DEBUG_LOG']
  config.include ScreenReaderHelpers, :screen_reader
  config.before(:each, :screen_reader) { Capybara.current_driver = :screen_reader }
end
