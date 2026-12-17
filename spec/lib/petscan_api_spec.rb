# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/petscan_api"

describe PetScanApi do
  describe '#page_titles_for_psid' do
    let(:psid) { 9964305 }
    let(:error_message) { 'PageList::run_batch_query: SQL query error[1]' }

    it 'raises PetscanResponseError with the psid and PetScan error message' do
      stub_request(:get, "https://petscan.toolforge.org/?psid=#{psid}&format=json")
        .to_return(status: 200, body: { error: error_message }.to_json)

      expect { described_class.new.page_titles_for_psid(psid) }
        .to raise_error(PetScanApi::PetscanResponseError, "psid #{psid}: #{error_message}")
    end
  end
end
