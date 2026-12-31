# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/tickets/ticket_query_object"

describe TicketQueryObject do
  let(:course) { create(:course, slug: 'School/Course_(2026)') }
  let(:course_ticket) do
    TicketDispenser::Dispenser.call(
      content: 'Course ticket content',
      project_id: course.id,
      owner_id: nil,
      details: { subject: 'Course ticket subject' }
    )
  end
  let(:no_course_ticket) do
    TicketDispenser::Dispenser.call(
      content: 'Orphaned ticket content',
      project_id: nil,
      owner_id: nil,
      details: { subject: 'Orphaned ticket subject' }
    )
  end

  before do
    course_ticket
    no_course_ticket
  end

  describe '#search' do
    it 'returns tickets belonging to the matching course slug' do
      results = described_class.new(by_course: course.slug).search

      expect(results).to contain_exactly(course_ticket)
    end

    it 'returns no tickets when the course slug does not exist even if a ticket has no course' do
      results = described_class.new(by_course: 'Unknown_School/missing_course').search

      expect(results).to be_empty
    end

    it 'returns no tickets when an unknown course slug is combined with another matching filter' do
      results = described_class.new(
        by_course: 'Unknown_School/missing_course',
        in_content: 'Orphaned'
      ).search

      expect(results).to be_empty
    end

    it 'returns all tickets when by_course is blank' do
      results = described_class.new(by_course: '').search

      expect(results).to contain_exactly(course_ticket, no_course_ticket)
    end
  end
end
