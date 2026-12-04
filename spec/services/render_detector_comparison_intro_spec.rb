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

  describe 'options' do
    it "renders a view's options, each on the view's dataset unless it names another" do
      File.write(path, <<~YAML)
        views:
          - key: factors
            title: Factors
            description: By [model](option:model) and [false positives](option:fp).
            selection: { detectors: [p41] }
            options:
              model: { selection: { detectors: [p41], group: strategy } }
              fp: { dataset: known_human, selection: { detectors: [o5] } }
      YAML
      view = described_class.new(dir:).result[:views].first

      expect(view[:options]).to eq(
        'model' => { dataset: 'topics',
                     selection: { 'detectors' => ['p41'], 'group' => 'strategy' } },
        'fp' => { dataset: 'known_human', selection: { 'detectors' => ['o5'] } }
      )
      expect(view[:description_html]).to include('<a href="option:model">model</a>')
    end

    it 'refuses a link to an option the view does not define' do
      File.write(path, <<~YAML)
        views:
          - key: factors
            title: Factors
            description: By [model](option:modle).
            options:
              model: { selection: { detectors: [p41] } }
      YAML

      expect { described_class.new(dir:) }
        .to raise_error(described_class::UnknownOption, /"factors".*"modle"/)
    end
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

  it 'makes the December 2026 edition the default, with every detector in its false positives' do
    result = described_class.new.result

    expect(result).to include(edition: '2026-12', latest: true)
    reliable = result[:views].find { |view| view[:key] == 'commercial-detectors-reliable' }
    false_positives = reliable[:options]['false-positives']
    expect(false_positives[:dataset]).to eq('known_human')
    expect(false_positives[:selection]['detectors'])
      .to eq(%w[p4 p41 a40 a15 o5 o5m gz pt opl opr dl])
  end
end
