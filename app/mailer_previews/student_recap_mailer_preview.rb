# frozen_string_literal: true

require_relative 'mailer_preview_helpers'

class StudentRecapMailerPreview < ActionMailer::Preview
  include MailerPreviewHelpers

  DESCRIPTION = 'Preview-only post-course impact recap prototype for students.'
  METHOD_DESCRIPTIONS = {
    student_recap_email: 'Sample post-course snapshot for an eligible student'
  }.freeze
  RECIPIENTS = 'student'

  def student_recap_email
    course = ended_example_course
    student = example_student
    StudentRecapMailer.email(course, student, recap: sample_recap(course, student))
  end

  private

  def ended_example_course
    course = example_course
    course.title = 'Advanced Topics in Data Structures and Algorithms'
    course.slug = 'Engineering/Advanced_Topics_in_Data_Structures_and_Algorithms_(Fall_2026)'
    course.start = 5.months.ago
    course.end = 1.month.ago
    course
  end

  def example_student
    User.new(username: 'mohit4901', email: 'mohittt0011@gmail.com', real_name: 'Mohit Mudgil')
  end

  def sample_recap(course, student)
    {
      course: { title: course.title, slug: course.slug,
                start_date: course.start.to_date, end_date: course.end.to_date },
      student: { username: student.username, greeting_name: student.real_name },
      metrics: { words_added: 620, references_added: 8, revisions_count: 14,
                 live_article_count: 2, new_article_count: 1,
                 total_course_period_views: 5150, deleted_article_count: 0 },
      articles: sample_articles,
      context: { deleted_article_count: 0, enrolled_in_later_course: false,
                 eligible: true, ineligibility_reasons: [] }
    }
  end

  def sample_articles
    [
      { title: 'Binary search tree',
        url: 'https://en.wikipedia.org/wiki/Binary_search_tree',
        permalink_url: 'https://en.wikipedia.org/wiki/?curid=123456',
        diff_url: 'https://en.wikipedia.org/w/index.php?diff=200&oldid=100',
        new_article: false, course_period_views: 4200 },
      { title: 'Dynamic programming',
        url: 'https://en.wikipedia.org/wiki/Dynamic_programming',
        permalink_url: 'https://en.wikipedia.org/wiki/?curid=654321',
        diff_url: 'https://en.wikipedia.org/w/index.php?diff=350&oldid=0',
        new_article: true, course_period_views: 950 }
    ]
  end
end
