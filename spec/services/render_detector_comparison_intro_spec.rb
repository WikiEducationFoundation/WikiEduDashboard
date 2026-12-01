# frozen_string_literal: true

require 'rails_helper'

describe RenderDetectorComparisonIntro do
  let(:dir) { Rails.root.join('tmp/detector_comparison_editions_spec') }
  let(:path) { dir.join('2026-10.yml') }

  before { FileUtils.mkdir_p(dir) }
  after { FileUtils.rm_rf(dir) }

  it 'renders the preamble and each view description as HTML, keeping the selections' do
    File.write(path, <<~YAML)
      preamble: |
        Some **findings**, with <script>alert(1)</script> left as text.

        Sage Ross
        Wiki Education
      views:
        - key: first
          title: First view
          description: See [Agpedia](https://agpedia.org).
          selection:
            detectors: [p4]
    YAML
    result = described_class.new(dir:).result

    expect(result[:preamble_html]).to include('<strong>findings</strong>')
    expect(result[:preamble_html]).not_to include('<script>')
    expect(result[:preamble_html]).to include("Sage Ross<br>\nWiki Education")
    view = result[:views].first
    expect(view).to include(key: 'first', title: 'First view', dataset: 'topics',
                            selection: { 'detectors' => ['p4'] })
    expect(view[:description_html]).to include('<a href="https://agpedia.org">Agpedia</a>')
  end

  describe 'editions' do
    before do
      File.write(path, "preamble: October\nviews:\n  - key: old\n    title: Old\n")
      File.write(dir.join('2026-12.yml'),
                 "preamble: December\nviews:\n  - key: new\n    title: New\n")
      File.write(dir.join('notes.yml'), "preamble: not an edition\n")
    end

    it 'shows the newest edition by default and lists every edition, newest first' do
      result = described_class.new(dir:).result

      expect(result).to include(edition: '2026-12', latest: true)
      expect(result[:views].map { |view| view[:key] }).to eq(['new'])
      expect(result[:editions]).to eq([{ key: '2026-12', label: 'December 2026' },
                                       { key: '2026-10', label: 'October 2026' }])
    end

    it 'shows an older edition on request' do
      result = described_class.new(edition: '2026-10', dir:).result

      expect(result).to include(edition: '2026-10', latest: false)
      expect(result[:preamble_html]).to include('October')
    end

    it 'refuses an edition that does not exist' do
      expect { described_class.new(edition: '2025-01', dir:) }
        .to raise_error(described_class::UnknownEdition)
    end
  end

  it 'reads the October 2026 edition shipped in config' do
    result = described_class.new(edition: '2026-10').result

    expect(result[:views].map { |view| view[:key] }).to include('pangram-vs-originality')
    false_positives = result[:views].find { |view| view[:key] == 'false-positives' }
    expect(false_positives[:selection]['detectors']).to eq(%w[p4 a40 a15 opl opr])
  end
end
