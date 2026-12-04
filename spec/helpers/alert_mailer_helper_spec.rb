# frozen_string_literal: true

require 'rails_helper'

describe AlertMailerHelper do
  describe '#alert_type_name' do
    it 'splits the type into words, keeping acronyms together' do
      expect(helper.alert_type_name('DYKNominationAlert')).to eq('DYK Nomination Alert')
      expect(helper.alert_type_name('NoTaEnrolledAlert')).to eq('No Ta Enrolled Alert')
    end

    it 'capitalizes AI' do
      expect(helper.alert_type_name('MainspaceAiFollowupAlert'))
        .to eq('Mainspace AI Followup Alert')
    end
  end

  describe '#alert_detail_label' do
    it 'humanizes details keys' do
      expect(helper.alert_detail_label(:ai_edit_alert_ids)).to eq('AI edit alert ids')
      expect(helper.alert_detail_label('heard_from')).to eq('Heard from')
    end
  end

  describe '#alert_detail_present?' do
    it 'skips only nil and empty values' do
      expect([nil, '', [], {}].map { |v| helper.alert_detail_present?(v) }).to all(be false)
      expect([false, 0, 'x'].map { |v| helper.alert_detail_present?(v) }).to all(be true)
    end
  end
end
