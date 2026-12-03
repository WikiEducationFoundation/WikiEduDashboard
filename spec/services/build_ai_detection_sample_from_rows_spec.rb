# frozen_string_literal: true

require 'rails_helper'

describe BuildAiDetectionSampleFromRows do
  let(:text) { (['Prose added to the article during the course.'] * 60).join(' ') }
  let(:diff_url) { 'https://en.wikipedia.org/w/index.php?diff=1016458317&oldid=998714259' }
  let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:wikitext) { 'Prose added to the article.<ref>{{cite book |last=Smith |year=2020}}</ref>' }

  before do
    allow(GetRevisionPlaintext).to receive(:new)
      .and_return(instance_double(GetRevisionPlaintext, plain_text: text,
                                  changed_wikitext: wikitext))
  end

  it 'creates a unit per URL with the added text and the given attributes' do
    builder = described_class.new(
      sample_name: 'march',
      rows: [{ url: diff_url, ground_truth: 'human', provenance: 'pre_llm_term',
               campaign_slug: 'spring_2021', notes: 'bibliography page',
               factors: { 'topic' => 'Bees' }, metadata: { 'character_sum' => 4000 } }]
    )

    expect(GetRevisionPlaintext).to have_received(:new)
      .with(1016458317, enwiki, diff_mode: true, from_rev: 998714259)
    unit = builder.created.first
    expect(builder.summary).to include(created: 1, skipped: 0, existing: 0)
    expect(unit).to have_attributes(sample_name: 'march', wiki_id: enwiki.id,
                                    rev_id: 1016458317, from_rev_id: 998714259,
                                    diff_mode: true, url: diff_url,
                                    ground_truth: 'human', provenance: 'pre_llm_term',
                                    notes: 'bibliography page',
                                    campaign_slug: 'spring_2021', plain_text: text,
                                    source_text: wikitext, source_format: 'wikitext')
    expect(unit.factors).to eq('topic' => 'Bees')
    expect(unit.metadata).to eq('character_sum' => 4000)
  end

  it 'creates a text unit when a row carries text, keeping the url as a reference' do
    builder = described_class.new(
      sample_name: 'synthetic',
      rows: [{ text:, url: 'https://example.org/generated/1', ground_truth: 'ai',
               provenance: 'synthetic', factors: { 'model' => 'gpt-5', 'prompt' => 'naive' } }]
    )

    expect(GetRevisionPlaintext).not_to have_received(:new)
    unit = builder.created.first
    expect(unit).to have_attributes(rev_id: nil, wiki_id: nil, url: 'https://example.org/generated/1',
                                    ground_truth: 'ai', provenance: 'synthetic', plain_text: text)
    expect(unit.factors).to eq('model' => 'gpt-5', 'prompt' => 'naive')
  end

  it 'keeps the source text and format a text row carries' do
    reply = "Here is your article.\n\n```wikitext\n#{text}<ref>Smith 2020</ref>\n```"
    row = { text:, source_text: reply, source_format: 'model_reply' }
    builder = described_class.new(sample_name: 'synthetic', rows: [row])

    expect(builder.created.first)
      .to have_attributes(source_text: reply, source_format: 'model_reply')
  end

  it "stores a whole revision's wikitext, which the plaintext service does not compute" do
    allow(GetRevisionPlaintext).to receive(:new)
      .and_return(instance_double(GetRevisionPlaintext, plain_text: text, changed_wikitext: nil))
    content = instance_double(WikiApi::ArticleContent, revision_wikitext: wikitext)
    allow(WikiApi::ArticleContent).to receive(:new).with(enwiki).and_return(content)

    described_class.new(sample_name: 'march',
                        rows: [{ url: 'https://en.wikipedia.org/w/index.php?oldid=1009773007' }])

    expect(content).to have_received(:revision_wikitext).with(1009773007)
    expect(AiDetectionSample.last).to have_attributes(source_text: wikitext,
                                                      source_format: 'wikitext')
  end

  it 'keeps a revision unit without a source when its wikitext cannot be fetched' do
    allow(GetRevisionPlaintext).to receive(:new)
      .and_return(instance_double(GetRevisionPlaintext, plain_text: text, changed_wikitext: nil))
    content = instance_double(WikiApi::ArticleContent)
    allow(content).to receive(:revision_wikitext).and_raise(MediawikiApi::ApiError.new(nil))
    allow(WikiApi::ArticleContent).to receive(:new).and_return(content)

    builder = described_class.new(sample_name: 'march', rows: [{ url: diff_url }])

    expect(builder.created.first).to have_attributes(plain_text: text, source_text: nil,
                                                     source_format: nil)
  end

  it 'does not add the same text twice to a sample' do
    described_class.new(sample_name: 'synthetic', rows: [{ text: }])
    builder = described_class.new(sample_name: 'synthetic', rows: [{ text: }])

    expect(AiDetectionSample.count).to eq(1)
    expect(builder.summary).to include(created: 0, existing: 1)
  end

  it 'fetches the whole revision for an oldid-only URL' do
    described_class.new(sample_name: 'march',
                        rows: [{ url: 'https://en.wikipedia.org/w/index.php?oldid=1009773007' }])

    expect(GetRevisionPlaintext).to have_received(:new)
      .with(1009773007, enwiki, diff_mode: false, from_rev: nil)
    expect(AiDetectionSample.last.diff_mode).to be false
  end

  it 'does not add the same revision unit to a sample twice' do
    described_class.new(sample_name: 'march', rows: [{ url: diff_url }])
    builder = described_class.new(sample_name: 'march', rows: [{ url: diff_url }])

    expect(AiDetectionSample.count).to eq(1)
    expect(builder.summary).to include(created: 0, existing: 1)
  end

  it 'skips URLs without a revision and texts that are too short' do
    allow(GetRevisionPlaintext).to receive(:new)
      .and_return(instance_double(GetRevisionPlaintext, plain_text: 'short'))

    builder = described_class.new(
      sample_name: 'march',
      rows: [{ url: 'https://en.wikipedia.org/wiki/Some_Title' }, { url: diff_url },
             { text: 'tiny' }]
    )

    expect(AiDetectionSample.count).to eq(0)
    expect(builder.skipped.map { |s| s[:reason] })
      .to eq(['no revision in url', 'not enough text', 'not enough text'])
  end

  it 'keeps a short sentence when the sample sets a lower floor, for a study of short text' do
    sentence = 'The strike ended in March 1903.'
    builder = described_class.new(sample_name: 'short', rows: [{ text: sentence }, { text: 'Hi' }],
                                  min_text_length: 20)

    expect(builder.created.map(&:plain_text)).to eq([sentence])
    expect(builder.skipped.map { |s| s[:reason] }).to eq(['not enough text'])
  end

  it 'skips a unit whose text cannot be fetched' do
    allow(GetRevisionPlaintext).to receive(:new).and_raise(MediawikiApi::ApiError.new(nil))

    builder = described_class.new(sample_name: 'march', rows: [{ url: diff_url }])

    expect(builder.skipped.first[:reason]).to include('MediawikiApi::ApiError')
  end

  it 'skips revisions on wikis other than Wikipedia without fetching their text' do
    Wiki.find_by(project: 'wikidata') ||
      Wiki.new(language: nil, project: 'wikidata').save(validate: false)

    wikidata_url = 'https://www.wikidata.org/w/index.php?oldid=123456'

    builder = described_class.new(sample_name: 'march', rows: [{ url: wikidata_url }])

    expect(builder.skipped.first[:reason]).to eq('www.wikidata.org is not a Wikipedia')
    expect(GetRevisionPlaintext).not_to have_received(:new)
    expect(AiDetectionSample.count).to eq(0)
  end

  it 'skips a revision id too large for the 4-byte column without fetching its text' do
    oversized_url = 'https://en.wikipedia.org/w/index.php?oldid=2286888760'

    builder = described_class.new(sample_name: 'march', rows: [{ url: oversized_url }])

    expect(builder.skipped.first[:reason]).to include('2286888760')
    expect(GetRevisionPlaintext).not_to have_received(:new)
    expect(AiDetectionSample.count).to eq(0)
  end

  describe '.from_csv' do
    let(:march_csv) { Rails.root.join('spec/fixtures/files/detector_comparison_march_2026.csv') }

    it 'takes the url column and keeps the other columns as metadata' do
      builder = described_class.from_csv(sample_name: 'march', path: march_csv,
                                         url_column: 'cumulative_diff',
                                         ground_truth: 'human', provenance: 'pre_llm_term')

      expect(builder.created.count).to eq(3)
      unit = builder.created.first
      expect(unit).to have_attributes(ground_truth: 'human', provenance: 'pre_llm_term')
      expect(unit.metadata).to include('term' => 'spring_2021',
                                       'pangram_max_likelihood' => '0.00463095845397896',
                                       'imported_from' => 'detector_comparison_march_2026.csv')
      expect(unit.metadata).not_to have_key('cumulative_diff')
      expect(unit.factors).to eq({})
    end

    it 'reads text units with per-row attributes and factor_ columns' do
      path = Rails.root.join('tmp/exemplars_spec.csv')
      CSV.open(path, 'w') do |csv|
        csv << %w[text ground_truth provenance notes factor_topic factor_model factor_prompt source
                  source_text source_format]
        csv << [text, 'ai', 'synthetic', 'naive prompt', 'Bees', 'gpt-5', 'naive', 'generated',
                "## Bees\n#{text}", 'model_reply']
        csv << ["#{text} again", '', '', '', 'Bees', '', '', 'copied', '', '']
      end

      builder = described_class.from_csv(sample_name: 'exemplars', path:,
                                         ground_truth: 'ai_assisted', provenance: 'experiment')

      generated, copied = builder.created
      expect(generated).to have_attributes(ground_truth: 'ai', provenance: 'synthetic',
                                           notes: 'naive prompt', rev_id: nil,
                                           source_text: "## Bees\n#{text}",
                                           source_format: 'model_reply')
      expect(generated.factors).to eq('topic' => 'Bees', 'model' => 'gpt-5', 'prompt' => 'naive')
      expect(generated.metadata).to eq('source' => 'generated',
                                       'imported_from' => 'exemplars_spec.csv')
      expect(copied).to have_attributes(ground_truth: 'ai_assisted', provenance: 'experiment',
                                        notes: nil, source_text: nil)
      expect(copied.factors).to eq('topic' => 'Bees')
    ensure
      FileUtils.rm_f(path)
    end
  end
end
