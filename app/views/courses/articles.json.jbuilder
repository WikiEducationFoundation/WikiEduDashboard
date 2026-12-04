# frozen_string_literal: true

json.course do
  # Page by article_id so the query walks the unique (course_id, article_id) index
  # and stops at the limit. Ordering by articles_courses.id instead made MariaDB
  # scan the primary key across every course, which took seconds on large courses.
  articles_courses = @course.articles_courses.includes(article: :wiki).order(:article_id)
  articles_courses = articles_courses.search_by_course_and_user(@course, @user_id) if @user_id
  articles_courses = articles_courses.where('articles_courses.article_id > ?',
                                            @after_article_id || 0)
  json.articles articles_courses.limit(@limit) do |ac|
    article = ac.article
    json.articles_course_id ac.id
    json.call(ac, :character_sum, :references_count, :view_count, :new_article, :tracked, :user_ids)
    json.call(article, :id, :namespace, :deleted, :mw_page_id, :url)
    json.view_count calculate_view_count(ac.first_revision, ac.average_views, article.average_views,
                                         ac.view_count)
    json.average_views ac.average_views || article.average_views
    json.title article.full_title
    json.language article.wiki.language
    json.project article.wiki.project
    # Whether this wiki has a LiftWing articlequality model, so the frontend
    # knows whether to offer the article development graphs. Reuses the
    # already-loaded article.wiki (eager-loaded above) — no extra query.
    json.scoreable LiftWingApi.valid_wiki?(article.wiki)
    json.rating_num rating_priority(article.rating)
    json.pretty_rating rating_display(article.rating)
    json.rating default_class(article.rating)
  end
end
