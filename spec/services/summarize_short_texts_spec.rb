# frozen_string_literal: true

require 'rails_helper'

describe SummarizeShortTexts do
  include_context 'detector comparison data'

  let(:result) { described_class.new.result }
  let(:units) { result[:units].index_by { |unit| unit[:id] } }

  it 'lists both texts of each pair, leaving out excluded pairs whole' do
    expect(units.keys).to contain_exactly(short_student.id, short_ai.id)
    expect(result[:excluded]).to include('redirects' => 2)
  end

  it 'counts a pair listed under two reasons once, under the first' do
    allow(described_class).to receive(:exclusions)
      .and_return('references' => [1, 2], 'cite_errors' => [2, 3])
    expect(described_class.exclusion_counts).to eq('references' => 2, 'cite_errors' => 1)
  end

  it 'gives each text its side, partner, length band, edit type, model and scores' do
    expect(units[short_student.id]).to include(side: 'student', partner_id: short_ai.id,
                                               band: '1', edit_type: 'edit',
                                               title: 'Alan Baddeley')
    expect(units[short_ai.id]).to include(side: 'ai', partner_id: short_student.id,
                                          model: 'gpt-6-astra')
    expect(units[short_ai.id][:scores]['Pangram 4.1']).to include(label: 'AI', flagged: true)
    expect(units[short_student.id][:scores]).to be_empty
  end
end
