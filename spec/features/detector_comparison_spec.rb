# frozen_string_literal: true

require 'rails_helper'

describe 'AI detector comparison page', type: :feature, js: true do
  include_context 'published detector comparison data'

  let(:generated_cell) { "a[aria-label^='GPT-6 Astra, Assignment, Glacial stream']" }

  # Earlier specs can leave the window another size, such as 1920x1920. In a window that tall
  # the page ends before the ladder section can scroll up to the navbar, so use the suite's
  # default size (rails_helper.rb).
  # A stored GPTZero result: compact sentence scores, as GptzeroResponseParser#clean_result keeps.
  def gptzero_details(predicted_class, probability)
    { 'version' => '2026-11-04-base',
      'documents' => [{ 'predicted_class' => predicted_class,
                        'completely_generated_prob' => probability,
                        'sentence_scores' => {
                          'generated_prob' => [probability], 'paraphrased' => [0.01],
                          'highlight_sentence_for_ai' => [probability > 0.5]
                        } }] }
  end

  # Scores from two of the detectors the 16-topic table shows by default.
  def score_with_default_detectors
    generated.revision_ai_scores.create!(
      check_type: 'Pangram 4.1', check_origin: 'detector_comparison',
      avg_ai_likelihood: 0.7, max_ai_likelihood: 0.97,
      details: pangram_details([pangram_window(0.97, 0, split),
                                pangram_window(0.43, split, generated_text.length)], 'AI')
    )
    generated.revision_ai_scores.create!(
      check_type: 'GPTZero 5.0b', check_origin: 'detector_comparison',
      avg_ai_likelihood: 0.98, max_ai_likelihood: 0.98, details: gptzero_details('ai', 0.98)
    )
    human.revision_ai_scores.create!(
      check_type: 'Pangram 4.1', check_origin: 'detector_comparison',
      avg_ai_likelihood: 0.0, max_ai_likelihood: 0.0,
      details: pangram_details([pangram_window(0.0, 0, human_text.length)], 'Human')
    )
  end

  before do
    page.current_window.resize_to(1200, 1200)
    score_with_default_detectors
    PublishDetectorComparison.new
  end

  # The site scrolls smoothly, so wait for the element to arrive just below the fixed navbar.
  def scrolled_to?(id)
    50.times.any? do
      sleep 0.1
      top = page.evaluate_script("document.getElementById('#{id}').getBoundingClientRect().top")
      (60..140).cover?(top)
    end
  end

  # Page content from these editions ({ 'YYYY-MM' => YAML }) instead of the shipped ones.
  def with_editions(editions)
    dir = Rails.root.join('tmp/detector_comparison_feature_spec')
    FileUtils.mkdir_p(dir)
    editions.each { |key, yaml| File.write(dir.join("#{key}.yml"), yaml) }
    stub_const('RenderDetectorComparisonIntro::CONTENT_DIR', dir)
    yield
  ensure
    FileUtils.rm_rf(dir)
  end

  # A conclusion whose description links to a section of the 16-topic page's explanations.
  def with_ladder_link_view(&)
    with_editions('2026-10' => <<~YAML, &)
      views:
        - key: one
          title: First view
          description: See [the ladder](/detector_comparison/topics#open-weight-ladder).
          selection: { detectors: [a40], topics: all }
    YAML
  end

  describe 'for a visitor who is not logged in' do
    it 'shows the default selection and lets the grid be filtered' do
      visit '/detector_comparison/topics'
      expect(page).to have_css 'h1', text: 'Texts on 16 topics'
      within '.detector-comparison__topic-grid' do
        expect(page).to have_content 'Glacial stream'
        expect(page).to have_content 'Average, all topics'
        expect(page).to have_content "Article after the student's term"
        expect(page).to have_content 'Agpedia article'
        expect(page).to have_content 'Average across current models'
        expect(page).not_to have_content 'GPT-6 Astra'
        expect(page).to have_link 'Glacial stream',
                                  href: '/detector_comparison/topics/Glacial%20stream'
      end
      average_row = find('tr', text: 'Assignment', match: :first)
      average_row.find('.detector-comparison__cell span', match: :first).hover
      expect(page).to have_css '.detector-comparison__tooltip', text: '1 texts'
      find('summary', text: 'Change what the table shows').click
      check 'GPT-6 Astra'
      check 'Originality AI Allowance 15'
      within('.detector-comparison__topic-grid') { expect(page).to have_content 'Assignment' }
      find(generated_cell).hover
      within '.detector-comparison__tooltip' do
        expect(page).to have_content 'GPTZero'
        expect(page).to have_content '0.980 · AI'
        expect(page).to have_content 'not scored'
      end
      all('tr', text: 'Assignment').last.find('.detector-comparison__cell--average').hover
      expect(page).to have_css '.detector-comparison__tooltip', text: 'flagged'
      expect(page).to have_current_path(/models=/)
    end

    it 'sends a table selection made before the datasets had pages to the 16-topic table' do
      selection = 'models=gpt-6-astra&strategies=assignment'
      visit "/detector_comparison?#{selection}"
      expect(page).to have_current_path("/detector_comparison/topics?#{selection}")
      expect(page).to have_css generated_cell
    end

    it 'opens a text from its cell' do
      visit '/detector_comparison/topics?models=gpt-6-astra&strategies=assignment'
      find(generated_cell).click

      expect(page).to have_content 'GPT-6 Astra · Assignment · Glacial stream'
      expect(page).to have_content 'Detector results'
      expect(page).to have_content 'The call failed: HTTP 402'
      expect(page).to have_content(/research only/i)
      expect(page).to have_css 'mark.detector-comparison__window', count: 2
      expect(page).to have_link '[the article as it stood before the student’s term]'
      expect(page).to have_link 'Every text on Glacial stream'
    end

    it "shows each strategy's prompts with a topic placeholder" do
      visit '/detector_comparison/topics'
      find('summary', text: 'The prompts (3 turns').click
      expect(page).to have_content 'Assigned article: [topic]'
      expect(page).to have_content '[the article as it stood before the student’s term]'
    end

    it "opens a conclusion's table from anywhere on its card and shows it above the table" do
      visit '/detector_comparison'
      title = first('.detector-comparison__view-button').text
      first('.detector-comparison__view-cue').click
      expect(page).to have_current_path(%r{/detector_comparison/topics\?.*detectors=})
      within('.detector-comparison__active-view') { expect(page).to have_content title }
      click_link 'All conclusions'
      expect(page).to have_current_path('/detector_comparison')
      expect(scrolled_to?('detector-comparison-conclusions')).to be(true)
    end

    it "lists every detector with its website and opens each one's data" do
      visit '/detector_comparison'
      within('.detector-comparison__detector-list') do
        expect(page).to have_css 'li', count: 11
        expect(page).to have_link 'paratrace.net', href: 'https://paratrace.net'
        click_link 'Pangram 4.1'
      end
      expect(page).to have_current_path(%r{/detector_comparison/topics\?.*detectors=p41&})
      expect(page).to have_css 'h1', text: 'Texts on 16 topics'
    end

    it 'opens a false-positive conclusion on the known-human table' do
      with_editions('2026-12' => <<~YAML) do
        views:
          - key: fp
            title: Few false positives
            dataset: known_human
            selection: { detectors: [p41, opr] }
      YAML
        visit '/detector_comparison'
        find('.detector-comparison__view', text: /show in the known-human table/i).click
        expect(page).to have_current_path(%r{/detector_comparison/known_human\?})
        expect(page).to have_css '.detector-comparison__active-view', text: 'Few false positives'
        expect(page).to have_css 'th', text: 'Open Pangram (RoBERTa)'
      end
    end

    it "opens each of a conclusion's options from the links in its text" do
      with_editions('2026-12' => <<~YAML) do
        views:
          - key: reliable
            title: Detectors are reliable
            description: >-
              See [false positives](option:fp) and [Allowance 40](option:a40).
            selection: { detectors: [p41] }
            options:
              fp: { dataset: known_human, selection: { detectors: [opr] } }
              a40: { selection: { detectors: [a40], topics: all } }
      YAML
        visit '/detector_comparison'
        click_link 'false positives'
        expect(page).to have_current_path(%r{/detector_comparison/known_human\?})
        expect(page).to have_css 'th', text: 'Open Pangram (RoBERTa)'
        within('.detector-comparison__active-view') do
          expect(page).to have_content 'Detectors are reliable'
          expect(page).to have_css 'a[aria-current]', text: 'false positives'
          click_link 'Allowance 40'
        end
        expect(page).to have_current_path(%r{/detector_comparison/topics\?.*detectors=a40})
        within('.detector-comparison__active-view') do
          expect(page).to have_css 'a[aria-current]', text: 'Allowance 40'
          expect(page).not_to have_css 'a[aria-current]', text: 'false positives'
        end
      end
    end

    it 'lists the known-human texts with each detector and switches to the other dataset' do
      visit '/detector_comparison'
      click_link 'Known human writing'
      expect(page).to have_css 'h1', text: 'Known human writing'
      within('.detector-comparison__baseline-summary') do
        expect(page).to have_css 'tr', text: 'Pangram 4.1'
        expect(page).to have_content '97.50%'
      end
      click_link "Text #{human.id}"
      expect(page).to have_content "Student's additions: Glacial stream"
      click_link 'Every known-human text'
      click_link '16 topics'
      expect(page).to have_css 'h1', text: 'Texts on 16 topics'
    end

    it 'shows the short texts by length and opens each text with its pair' do
      visit '/detector_comparison'
      click_link 'Short texts'
      expect(page).to have_css 'h1', text: 'Short texts'
      expect(page).to have_css 'h2', text: '1 student edits and 1 AI edits'
      within('table', text: 'AI edits detected', match: :first) do
        expect(page).to have_css 'th', text: 'Pangram 4.1'
        expect(page).to have_css 'tr', text: /\A1\s+1\s+100%/
      end
      choose 'Words'
      expect(page).to have_current_path(/length=words/)
      expect(page).to have_css 'th', text: '<25'

      select 'AI edits', from: 'Texts'
      click_link 'Alan Baddeley'
      expect(page).to have_css 'h1', text: 'GPT-6 Astra edit: Alan Baddeley'
      click_link 'The student edit it is paired with'
      expect(page).to have_css 'h1', text: 'Student edit: Alan Baddeley'
      expect(page).not_to have_content 'ExampleStudent'
      click_link 'Every short text'
      expect(page).to have_css 'h1', text: 'Short texts'
    end

    it 'opens a short-text conclusion on the short-text tables' do
      with_editions('2026-12' => <<~YAML) do
        views:
          - key: short
            title: Short texts are hard
            dataset: short_texts
            description: Detectors miss short AI edits.
            selection: { detectors: [p41] }
      YAML
        visit '/detector_comparison'
        find('.detector-comparison__view', text: /show in the short-text tables/i).click
        expect(page).to have_current_path(%r{/detector_comparison/short_texts\?})
        expect(page).to have_css '.detector-comparison__active-view', text: 'Short texts are hard'
      end
    end

    it 'links the AI-written explanations to their authorship note' do
      visit '/detector_comparison/topics'
      find("h2 a[href='#detector-comparison-authorship']", text: '‡').click
      expect(page).to have_css '#detector-comparison-authorship',
                               text: 'from "How to read this page" to the end of the page'
    end

    it 'links the page title to the thanks for donated credits' do
      visit '/detector_comparison'
      find("h1 a[href='#detector-comparison-credits']", text: '†').click
      expect(page).to have_css '#detector-comparison-credits',
                               text: 'donated credits from Pangram, originality.ai, ParaTrace, ' \
                                     'and GPTZero'
    end

    it "keeps earlier editions' conclusions at their own address, opening the current data" do
      with_editions('2026-10' => <<~OCTOBER, '2026-12' => <<~DECEMBER) do
        preamble: The first round.
        views:
          - key: old
            title: Allowance 40 in October
            selection: { detectors: [a40], topics: all }
      OCTOBER
        preamble: The second round.
        views:
          - key: new
            title: Pangram in December
            selection: { detectors: [p4], topics: all }
      DECEMBER
        visit '/detector_comparison'
        expect(page).to have_content 'The second round.'
        expect(page).not_to have_css '.detector-comparison__edition-notice'
        within('.detector-comparison__editions') { click_link 'October 2026' }

        expect(page).to have_current_path('/detector_comparison/editions/2026-10')
        expect(page).to have_css '.detector-comparison__edition-notice',
                                 text: 'October 2026 conclusions'
        expect(page).to have_content 'The first round.'
        click_link 'Allowance 40 in October'
        expect(page).to have_current_path(/edition=2026-10/)
        within('.detector-comparison__active-view') do
          expect(page).to have_content 'Allowance 40 in October'
          click_link 'All conclusions'
        end
        expect(page).to have_current_path('/detector_comparison/editions/2026-10')

        click_link 'Latest edition'
        expect(page).to have_content 'The second round.'
      end
    end

    it 'follows a link in a view description to a section of the explanations' do
      with_ladder_link_view do
        visit '/detector_comparison'
        click_link 'the ladder'
        expect(page).to have_current_path('/detector_comparison/topics')
        expect(scrolled_to?('open-weight-ladder')).to be(true)
      end
    end

    it "keeps a view's selection when its description links to a section of the same page" do
      with_ladder_link_view do
        visit '/detector_comparison'
        first('.detector-comparison__view-cue').click
        within('.detector-comparison__active-view') { click_link 'the ladder' }
        expect(page).to have_current_path(/detectors=a40/)
        expect(page).to have_css '.detector-comparison__active-view', text: 'First view'
        expect(scrolled_to?('open-weight-ladder')).to be(true)
      end
    end

    it 'gives every cell a label with its verdicts, and shows an average on focus' do
      visit '/detector_comparison/topics?models=gpt-6-astra|average:models&strategies=assignment' \
            '&detectors=p4|a40'
      expect(page).to have_css "#{generated_cell}[aria-label*='A40 0.990, AI']"
      average = find("[role='img'][aria-label^='Average across current models, Assignment, " \
                     "Average, all topics, 1 texts: P4.0 mean']")
      expect(average[:'aria-label']).to include('1 of 1 flagged')
      average.execute_script('this.focus()')
      expect(page).to have_css '.detector-comparison__tooltip', text: '1 of 1 flagged'
    end

    it 'shows every text on a topic' do
      visit '/detector_comparison/topics/Glacial%20stream'
      expect(page).to have_css 'h1', text: 'Glacial stream'
      expect(page).to have_link "Student's additions"
      expect(page).to have_link "Article after the student's term"
      expect(page).to have_link 'Agpedia article'
      expect(page).to have_css "a[aria-label^='GPT-6 Astra, Assignment']"
    end

    it 'opens the paired student text' do
      visit "/detector_comparison/units/#{human.id}"
      expect(page).to have_content "Student's additions: Glacial stream"
      expect(page).to have_link 'Every text on Glacial stream'
    end
  end

  describe 'as a user who is not an admin' do
    before { login_as(create(:user)) }

    it 'shows the page' do
      visit '/detector_comparison/topics'
      expect(page).to have_css 'h1', text: 'Texts on 16 topics'
    end
  end
end
