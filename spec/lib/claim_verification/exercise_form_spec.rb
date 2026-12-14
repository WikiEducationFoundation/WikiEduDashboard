# frozen_string_literal: true

require 'rails_helper'
require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"

# The exercise's shape as declared in config/claim_verification_exercise.yml.
# These specs are about the mechanics the declaration relies on — numbering,
# gating, validation — rather than the particular questions asked, so that
# refining the exercise doesn't invalidate them.
describe ClaimVerification::ExerciseForm do
  let(:form) { described_class.new }

  # A path through the exercise where the student got the source, answering
  # every required question.
  let(:complete_answers) do
    { 'source_access' => 'accessed', 'verdict' => 'full_support' }
  end

  describe 'the declared steps' do
    it 'numbers the steps that show a heading, continuing the exercise count' do
      numbered = form.steps.select(&:numbered?)
      expect(numbered.map(&:number)).to eq((3..(2 + numbered.length)).to_a)
    end

    it 'gives an unnumbered step no heading' do
      unnumbered = form.steps.reject(&:numbered?)
      expect(unnumbered.map(&:heading)).to all(be_nil)
    end

    it 'composes the number into the heading rather than the copy' do
      step = form.steps.find { |candidate| candidate.id == 'find_source' }
      expect(step.heading).to eq("Step #{step.number}: Find the source")
    end

    it 'asks the find-the-source step first, the source evaluation being retired' do
      expect(form.steps.reject(&:retired).map(&:id).first).to eq('find_source')
    end
  end

  describe '#answer_keys' do
    it 'names every question, whatever the path through the exercise' do
      expect(form.answer_keys).to include('source_access', 'source_access_notes', 'verdict')
    end

    it 'leaves out retired questions, which are no longer accepted' do
      expect(form.answer_keys).not_to include('source_appropriate', 'claim_location',
                                              'other_comments')
    end

    it 'has no duplicates, since each key stores one answer' do
      expect(form.answer_keys.uniq).to eq(form.answer_keys)
    end
  end

  describe '#applicable_questions' do
    it 'skips a gated step until its answer opens it' do
      asked = form.applicable_questions('source_access' => 'nonexistent').map(&:id)
      expect(asked).not_to include('verdict')
    end

    it 'asks a gated step once its answer opens it' do
      asked = form.applicable_questions('source_access' => 'accessed').map(&:id)
      expect(asked).to include('verdict')
    end

    it 'asks a gated question only on the branch it belongs to' do
      expect(form.applicable_questions('source_access' => 'inaccessible').map(&:id))
        .to include('source_access_notes')
    end

    it 'asks the ungated questions whatever the answers' do
      expect(form.applicable_questions({}).map(&:id)).to eq(['source_access'])
    end

    it 'never asks a retired question, whatever the answers' do
      asked = form.applicable_questions(complete_answers).map(&:id)
      expect(asked).not_to include('source_appropriate', 'claim_location', 'other_comments')
    end
  end

  describe '#applicable_answers' do
    it 'keeps the answers the exercise asked for' do
      expect(form.applicable_answers(complete_answers)).to eq(complete_answers)
    end

    it 'drops answers to questions the path never asked' do
      submitted = complete_answers.merge('source_access' => 'nonexistent')
      expect(form.applicable_answers(submitted).keys).not_to include('verdict')
    end

    it 'drops keys the exercise does not ask at all' do
      submitted = complete_answers.merge('favourite_otter' => 'Sea')
      expect(form.applicable_answers(submitted).keys).not_to include('favourite_otter')
    end

    it 'drops blank answers rather than storing them' do
      submitted = { 'source_access' => 'inaccessible', 'source_access_notes' => '' }
      expect(form.applicable_answers(submitted).keys).not_to include('source_access_notes')
    end

    it 'drops answers to retired questions' do
      submitted = complete_answers.merge('source_appropriate' => 'appropriate',
                                         'claim_location' => 'Page 4')
      expect(form.applicable_answers(submitted)).to eq(complete_answers)
    end

    it 'accepts string or symbol keys from the client' do
      expect(form.applicable_answers(complete_answers.symbolize_keys))
        .to eq(complete_answers)
    end
  end

  describe '#errors_in' do
    it 'accepts a complete set of answers' do
      expect(form.errors_in(complete_answers)).to be_empty
    end

    it 'reports a required question left unanswered' do
      expect(form.errors_in(complete_answers.except('verdict')))
        .to include(/verdict is required/)
    end

    it 'reports a choice answered with something it does not offer' do
      expect(form.errors_in(complete_answers.merge('verdict' => 'sort_of')))
        .to include(/not an accepted answer for verdict/)
    end

    # An answer the exercise used to offer stays valid, so a response recorded
    # with it can still be edited and re-saved.
    it 'accepts a retired option as an answer' do
      expect(form.errors_in(complete_answers.merge('verdict' => 'mostly_supports'))).to be_empty
    end

    it 'does not require a question the path never asked' do
      answers = complete_answers.except('verdict').merge('source_access' => 'nonexistent')
      expect(form.errors_in(answers)).to be_empty
    end

    it 'never requires a free-text question' do
      expect(form.questions.select(&:required).map(&:type).uniq).to eq(['choice'])
    end
  end

  # The point of declaring the exercise in config is that refining it needs no
  # code change, so the mechanics must follow the declaration rather than the
  # questions this exercise currently happens to ask. A stand-in declaration
  # with entirely different questions proves that.
  describe 'with a different declaration' do
    let(:declaration) do
      { 'first_step_number' => 1,
        'steps' => [
          { 'id' => 'pick',
            'questions' => [{ 'id' => 'colour', 'type' => 'choice', 'required' => true,
                              'options' => %w[red blue], 'retired_options' => %w[green] },
                            { 'id' => 'pick_another', 'type' => 'prompt',
                              'action' => 'choose_different_claim',
                              'visible_when' => { 'colour' => ['blue'] } }] },
          { 'id' => 'explain', 'visible_when' => { 'colour' => ['red'] },
            'illustration' => 'colour_wheel',
            'questions' => [{ 'id' => 'shade', 'type' => 'text' }] },
          { 'id' => 'note', 'visible_when' => { 'colour' => true },
            'questions' => [{ 'id' => 'why', 'type' => 'text' },
                            { 'id' => 'why_before', 'type' => 'text', 'retired' => true }] },
          { 'id' => 'old', 'retired' => true,
            'questions' => [{ 'id' => 'size', 'type' => 'choice', 'required' => true,
                              'options' => %w[big small] }] }
        ] }
    end

    before { allow(described_class).to receive(:definition).and_return(declaration) }

    it 'asks whatever the declaration names' do
      expect(form.answer_keys).to eq(%w[colour shade why])
    end

    it 'numbers from the declared first step number, skipping a retired step' do
      expect(form.steps.map(&:number)).to eq([1, 2, 3, nil])
    end

    it 'validates a choice against the options the declaration gives it' do
      expect(form.errors_in('colour' => 'purple'))
        .to include(/not an accepted answer for colour/)
    end

    it 'accepts a retired option without offering it' do
      expect(form.errors_in('colour' => 'green')).to be_empty
      expect(form.questions.first.options).not_to include('green')
      expect(form.questions.first.retired_options).to eq(['green'])
    end

    # An option's description is looked up from the copy alongside its label,
    # and is simply absent from options the copy says nothing more about.
    it 'labels an option with a description only when the copy provides one' do
      copy = { colour_options: { red: 'Red', blue: 'Blue' },
               colour_option_descriptions: { red: 'Like a fire engine' } }
      I18n.backend.store_translations(:en, claim_verification: { form: copy })
      labels = form.questions.first.option_labels
      expect(labels.find { |option| option[:value] == 'red' })
        .to eq(value: 'red', label: 'Red', description: 'Like a fire engine')
      expect(labels.find { |option| option[:value] == 'blue' }).to eq(value: 'blue', label: 'Blue')
    end

    # The SPA knows which illustration components exist; the declaration just
    # names one, and most steps name none.
    it 'passes a step\'s illustration through as declared' do
      expect(form.steps.map(&:illustration)).to eq([nil, 'colour_wheel', nil, nil])
    end

    it 'gates a step on the answer the declaration names' do
      expect(form.applicable_questions('colour' => 'blue').map(&:id)).not_to include('shade')
    end

    it 'opens the gated step on the answer that satisfies it' do
      expect(form.applicable_questions('colour' => 'red').map(&:id)).to eq(%w[colour shade why])
    end

    it 'holds back a step gated on `true` while its question is unanswered' do
      expect(form.applicable_questions({}).map(&:id)).to eq(['colour'])
    end

    it 'opens a step gated on `true` on any answer, not a named one' do
      expect(form.applicable_questions('colour' => 'blue').map(&:id))
        .to eq(%w[colour pick_another why])
    end

    # A prompt sits among the questions and is gated like one, but takes no
    # answer: nothing to permit, store or require.
    it 'shows a prompt on the answer that opens it, but never stores anything for it' do
      expect(form.applicable_questions('colour' => 'red').map(&:id)).not_to include('pick_another')
      expect(form.answer_keys).not_to include('pick_another')
      expect(form.applicable_answers('colour' => 'blue', 'pick_another' => 'yes'))
        .to eq('colour' => 'blue')
      expect(form.errors_in('colour' => 'blue')).to be_empty
    end

    # Retired items stay declared, so recorded answers can still be labelled,
    # but are never asked, required or accepted.
    it 'keeps retired questions declared but never asks them' do
      expect(form.questions.map(&:id)).to include('why_before', 'size')
      expect(form.applicable_questions('colour' => 'red').map(&:id)).to eq(%w[colour shade why])
    end

    it 'does not require a question in a retired step' do
      expect(form.errors_in('colour' => 'red')).to be_empty
    end

    it 'does not accept answers to retired questions' do
      expect(form.answer_keys).not_to include('why_before', 'size')
      expect(form.applicable_answers('colour' => 'red', 'why_before' => 'Because', 'size' => 'big'))
        .to eq('colour' => 'red')
    end

    it 'names the action a prompt performs' do
      prompt = form.questions.find { |question| question.id == 'pick_another' }
      expect(prompt.action).to eq('choose_different_claim')
      expect(prompt).not_to be_answerable
    end
  end
end
