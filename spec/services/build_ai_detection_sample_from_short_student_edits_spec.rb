# frozen_string_literal: true

require 'rails_helper'

describe BuildAiDetectionSampleFromShortStudentEdits do
  let(:course) { create(:course) }
  let(:student) { create(:user, username: 'Student A') }
  let(:finder) do
    instance_double(ShortEditCandidates, core_page_ids: Set[900], core_text_shas: Set.new,
                                         students: { student.id => [[course.id, 'spring_2021']] })
  end
  let(:one_sentence) { 'The strike ended in March 1903 after the growers gave in.' }
  let(:three_sentences) do
    'The strike began in February. It ended in March. Growers recognized the union briefly.'
  end
  # Edit texts by revision id, as GetRevisionPlaintext would extract them.
  let(:texts) { { 11 => one_sentence, 12 => three_sentences, 13 => three_sentences } }
  # Overrides of how DiffEditSummary describes an edit, by revision id.
  let(:summaries) { {} }
  let(:extractors) { {} }

  def edit(revid, pageid, parentid: revid - 1, tags: [])
    { 'revid' => revid, 'parentid' => parentid, 'pageid' => pageid, 'title' => "Page #{pageid}",
      'timestamp' => '2021-03-01T12:00:00Z', 'sizediff' => 120, 'comment' => 'expand',
      'tags' => tags, 'course_id' => course.id, 'campaign_slug' => 'spring_2021' }
  end

  def summary_for(revid)
    instance_double(DiffEditSummary, edit_type: revid == 13 ? 'edit' : 'addition',
                                     hunk_count: 1, new_prose_words: 10, changed_fraction: 1.0,
                                     first_changed_line: 40, replaced_text: '',
                                     **summaries.fetch(revid, {}))
  end

  def build(**options)
    described_class.new(sample_name: 'short', terms: %w[spring_2021], **options)
  end

  before do
    allow(ShortEditCandidates).to receive(:new).and_return(finder)
    allow(GetRevisionPlaintext).to receive(:new) do |revid, *|
      extractors[revid] = instance_double(WikiApi::DiffWikitextExtractor, moved_text?: false,
                                          changes: [{ kind: :new_line }])
      instance_double(GetRevisionPlaintext, plain_text: texts.fetch(revid),
                                            diff_extractor: extractors[revid],
                                            changed_wikitext: "wikitext #{revid}")
    end
    allow(DiffEditSummary).to receive(:new) { |extractor| summary_for(extractors.key(extractor)) }
  end

  it "keeps a student's edits by sentence band and edit type, labeled human" do
    allow(finder).to receive(:student_edits)
      .and_return([edit(11, 1), edit(12, 2, tags: ['mw-reverted'])])

    builder = build

    expect(builder.created.map { |unit| unit.factors.values_at('band', 'edit_type') })
      .to contain_exactly(%w[1 addition], %w[2-3 addition])
    unit = builder.created.find { |created| created.rev_id == 12 }
    expect(unit).to have_attributes(from_rev_id: 11, diff_mode: true, ground_truth: 'human',
                                    provenance: 'pre_llm_term', campaign_slug: 'spring_2021',
                                    course_id: course.id, source_text: 'wikitext 12')
    expect(unit.factors).to include('sentences' => '3', 'reverted_later' => 'true')
    expect(unit.metadata).to include('user' => 'Student A', 'page_id' => 2,
                                     'first_changed_line' => 40, 'changed_fraction' => 1.0,
                                     'change_kinds' => { 'new_line' => 1 })
  end

  it 'leaves out core pages and a second edit to the same page' do
    allow(finder).to receive(:student_edits)
      .and_return([edit(11, 900), edit(12, 2), edit(13, 2)])

    expect(build.created.map(&:rev_id)).to eq([12]).or eq([13])
  end

  it 'leaves out page creations, scattered edits and copyedits' do
    summaries[12] = { hunk_count: 2 }
    summaries[13] = { changed_fraction: 0.05 }
    allow(finder).to receive(:student_edits)
      .and_return([edit(11, 1, parentid: 0), edit(12, 2), edit(13, 3)])

    builder = build

    expect(builder.created).to be_empty
    expect(builder.report[:skipped])
      .to eq('page creation' => 1, 'several places' => 1, 'copyedit' => 1)
  end

  it 'stops filling a band and type once its quota is met' do
    other = create(:user, username: 'Student B')
    enrollment = [[course.id, 'spring_2021']]
    allow(finder).to receive(:students).and_return(student.id => enrollment, other.id => enrollment)
    allow(finder).to receive(:student_edits).and_return([edit(12, 2), edit(13, 3)],
                                                        [edit(14, 4), edit(15, 5)])
    texts.merge!(14 => three_sentences, 15 => three_sentences)

    builder = build(per_band: 2)

    expect(builder.report[:cells]).to include('2-3/addition' => 1, '2-3/edit' => 1)
    expect(builder.report[:skipped]).to eq('2-3/addition full' => 2)
  end

  it 'remembers visited students, and tries again a student whose listing failed' do
    allow(finder).to receive(:student_edits).and_return(nil, [edit(11, 1)], [edit(12, 2)])

    expect(build.report[:skipped]).to eq('contributions unavailable' => 1)
    expect(build.created.map(&:rev_id)).to eq([11])
    expect(build.created).to be_empty
    expect(AiDetectionSample.where(sample_name: 'short').count).to eq(1)
  end

  it 'keeps visited students packed, and reads the plain list that earlier runs saved' do
    other = create(:user, username: 'Student B')
    allow(finder).to receive(:students)
      .and_return({ student.id => [[course.id, 'spring_2021']],
                    other.id => [[course.id, 'spring_2021']] })
    allow(finder).to receive(:student_edits).and_return([edit(12, 2)])
    Setting.create!(key: 'short_student_edits/short', value: { 'visited' => [student.id] })

    expect(build.created.map(&:rev_id)).to eq([12])
    value = Setting.find_by(key: 'short_student_edits/short').value
    expect(value.keys).to eq(['visited_ids'])
    expect(PackedIds.unpack(value['visited_ids'])).to eq([student.id, other.id].sort)
    expect(finder).to have_received(:student_edits).once
  end

  it 'takes students only from terms before ChatGPT' do
    allow(finder).to receive(:student_edits).and_return([edit(11, 1)])
    allow(finder).to receive(:students).with([]).and_return({})

    builder = described_class.new(sample_name: 'short', terms: %w[fall_2022])

    expect(builder.created).to be_empty
    expect(finder).to have_received(:students).with([])
  end
end
