# frozen_string_literal: true

require 'rails_helper'

describe ProcessHealthCheck do
  let(:key) { 'SomeWorker' }
  let(:record) { described_class.find_by(key:) }

  describe '.track' do
    it 'returns the block value and records a success' do
      expect(described_class.track(key) { :done }).to eq(:done)
      expect(record).to have_attributes(last_outcome: 'succeeded', consecutive_failures: 0,
                                        failing_since: nil)
      expect(record.last_succeeded_at).to be_present
    end

    it 're-raises and records the error' do
      expect { described_class.track(key) { raise ArgumentError, 'bad input' } }
        .to raise_error(ArgumentError)
      expect(record).to have_attributes(last_outcome: 'failed', consecutive_failures: 1,
                                        last_error: 'ArgumentError: bad input')
      expect(record).to be_failing
    end

    it 'keeps the start of a failure streak and counts its failures' do
      travel_to(2.days.ago) { described_class.record_failure(key, StandardError.new('one')) }
      first_failure = record.failing_since
      described_class.record_failure(key, StandardError.new('two'))

      expect(record.reload.failing_since).to eq(first_failure)
      expect(record).to have_attributes(consecutive_failures: 2, last_error: 'StandardError: two')
    end

    it 'ends the failure streak on success but keeps the last error' do
      described_class.record_failure(key, StandardError.new('flaky'))
      described_class.track(key) { nil }
      expect(record).to have_attributes(failing_since: nil, consecutive_failures: 0,
                                        last_error: 'StandardError: flaky')
      expect(record.last_failed_at).to be_present
    end

    it 'does not count an interrupt, such as Sidekiq shutting down, as a failure' do
      expect { described_class.track(key) { raise Interrupt } }.to raise_error(Interrupt)
      expect(record).to be_nil
    end

    it 'does not let a failure to record break the tracked process' do
      allow(described_class).to receive(:find_by).and_raise(ActiveRecord::StatementInvalid)
      expect(Sentry).to receive(:capture_exception)
      expect(described_class.track(key) { :done }).to eq(:done)
    end
  end

  describe '.record_skipped' do
    it 'marks the processes skipped without touching their last success' do
      described_class.record_success(key)
      succeeded_at = record.last_succeeded_at
      described_class.record_skipped([key, 'OtherStep'])

      expect(record.reload).to be_skipped
      expect(record.last_succeeded_at).to eq(succeeded_at)
      expect(described_class.find_by(key: 'OtherStep')).to be_skipped
    end
  end
end
