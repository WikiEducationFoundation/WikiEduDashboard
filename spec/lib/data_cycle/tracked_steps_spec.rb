# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/data_cycle/tracked_steps"

describe TrackedSteps do
  let(:ran) { [] }
  let(:logged) { [] }
  let(:steps) do
    described_class.new(log: ->(message) { logged << message })
                   .add('First', 'Running first') { ran << :first }
                   .add('Second', 'Running second') { ran << :second }
                   .add('Third', 'Running third') { ran << :third }
  end

  def outcome(key)
    ProcessHealthCheck.find_by(key:)&.last_outcome
  end

  it 'runs and logs the steps in order, recording each success' do
    steps.run
    expect(ran).to eq(%i[first second third])
    expect(logged).to eq(['Running first', 'Running second', 'Running third'])
    expect(%w[First Second Third].map { |key| outcome(key) }).to all(eq('succeeded'))
  end

  it 'stops at a failing step, records the later steps as skipped, and re-raises' do
    steps.add('Fourth', 'Running fourth') { ran << :fourth }
    allow(ran).to receive(:<<).and_call_original
    allow(ran).to receive(:<<).with(:second).and_raise(StandardError, 'broken')

    expect { steps.run }.to raise_error(StandardError, 'broken')
    expect(ran).to eq(%i[first])
    expect(%w[First Second Third Fourth].map { |key| outcome(key) })
      .to eq(%w[succeeded failed skipped skipped])
  end
end
