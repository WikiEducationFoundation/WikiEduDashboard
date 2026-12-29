require 'sidekiq/web'
require 'sidekiq-status/web'

# Page titles on Wikipedia may include dots, so this constraint is needed.

Rails.application.routes.draw do
  get 'errors/file_not_found'
  get 'errors/unprocessable'
  get 'errors/login_error'
  get 'errors/internal_server_error'
  get 'errors/incorrect_passcode'
  put 'errors/incorrect_passcode'

  # Sessions
  # This is for when you open a login link in a new tab, which prevents Rails JS from
  # intercepting the click and issuing a post request. Omniauth login is post-only.
  get 'users/auth/mediawiki', to: redirect('/')
  devise_for :users, controllers: { omniauth_callbacks: 'omniauth_callbacks' }

  devise_scope :user do
    # OmniAuth may fall back to :new_user_session when the OAuth flow fails.
    # So, we treat it as a login error.
    get 'sign_in', to: 'errors#login_error', as: :new_user_session

    delete 'sign_out', to: 'users#signout', as: :destroy_user_session
    # Signing out takes a DELETE; old links and bookmarks just go home.
    get 'sign_out', to: redirect('/')
  end

  get '/settings/all_admins' => 'settings#all_admins'
  post '/settings/upgrade_admin' => 'settings#upgrade_admin'
  post '/settings/downgrade_admin' => 'settings#downgrade_admin'

  get '/settings/special_users' => 'settings#special_users'
  post '/settings/upgrade_special_user' => 'settings#upgrade_special_user'
  post '/settings/downgrade_special_user' => 'settings#downgrade_special_user'


  get '/settings/disallowed_users' => 'settings#disallowed_users'
  post '/settings/add_disallowed_user' => 'settings#add_disallowed_user'
  post '/settings/remove_disallowed_user' => 'settings#remove_disallowed_user'


  post '/settings/update_salesforce_credentials' => 'settings#update_salesforce_credentials'

  get '/settings/course_creation' => 'settings#course_creation'
  post '/settings/update_course_creation' => 'settings#update_course_creation'

  get '/settings/default_campaign' => 'settings#default_campaign'
  post '/settings/add_featured_campaign' => 'settings#add_featured_campaign'
  post '/settings/remove_featured_campaign' => 'settings#remove_featured_campaign'
  post '/settings/update_default_campaign' => 'settings#update_default_campaign'

  get '/settings/fetch_impact_stats' => 'settings#fetch_impact_stats'
  post '/settings/update_impact_stats' => 'settings#update_impact_stats'

  get '/settings/fetch_site_notice' => 'settings#fetch_site_notice'
  post '/settings/update_site_notice' => 'settings#update_site_notice'


  # Griddler allows us to receive incoming emails. The path for incoming
  # emails is /email_processor; InboundEmailsController checks Mailgun's
  # signature before handing them to Griddler.
  post '/email_processor' => 'inbound_emails#create', as: :email_processor

  #UserProfilesController
  controller :user_profiles do
    get 'users/:username/taught_courses_articles' => 'user_profiles#taught_courses_articles',
        constraints: { username: /[^\/]+/, format: 'json' }
    get 'users/:username/user_articles' => 'user_profiles#user_articles',
        constraints: { username: /[^\/]+/, format: 'json' }
    get 'users/:username/stats' => 'user_profiles#stats',
        constraints: { username: /[^\/]+/, format: 'json' }
    get 'users/:username/stats_graphs' => 'user_profiles#stats_graphs',
        constraints: { username: /[^\/]+/, format: 'json' }
    delete 'users/:username/profile_image' => 'user_profiles#delete_profile_image',
           as: 'delete_profile_image', constraints: { username: /[^\/]+/ }
    get 'users/:username/update_email_preferences' => 'user_profiles#update_email_preferences',
        constraints: { username: /[^\/]+/ }
    get 'update_email_preferences/:username' => 'user_profiles#update_email_preferences',
        constraints: { username: /.*/ }
    get 'users/:username/stats/:metric' => 'user_profiles#show',
        constraints: { username: /[^\/]+/, metric: /[^\/]+/ }
    get 'users/:username/:profile_section' => 'user_profiles#show',
        constraints: {
          username: /[^\/]+/,
          profile_section: /course-details|uploads|training/
        }
    get 'users/:username' => 'user_profiles#show' , constraints: { username: /.*/ }
    post 'users/update' => 'user_profiles#update', as: 'update_user_profile'
    patch 'users/update' => 'user_profiles#update'
    post 'users/update/:username' => 'user_profiles#update' , constraints: { username: /.*/ }
  end

  #PersonalDataController
  controller :personal_data do
    get 'download_personal_data' => 'personal_data#show'
    get 'download_personal_data_csv' => 'personal_data#personal_data_csv'
  end

  # Users
  resources :users, only: [:index, :show], param: :username, constraints: { username: /.*/ }

  resources :assignments, only: [:create, :destroy] do
    patch '/status' => 'assignments#update_status'
    resources :assignment_suggestions, only: [:create, :destroy]
  end
  patch '/assignments/:id/update_sandbox_url' => 'assignments#update_sandbox_url'
  put '/assignments/:assignment_id/claim' => 'assignments#claim'
  post '/assignments/assign_reviewers_randomly' => 'assignments#assign_reviewers_randomly'
  get 'copy_available_articles/preview' => 'copy_available_articles#preview'
  post 'copy_available_articles' => 'copy_available_articles#create'

  get 'mass_enrollment/:course_id'  => 'mass_enrollment#index',
      constraints: { course_id: /.*/ }
  post 'mass_enrollment/:course_id'  => 'mass_enrollment#add_users',
      constraints: { course_id: /.*/ }

  get '/requested_accounts_campaigns/*campaign_slug/create' => 'requested_accounts_campaigns#create_accounts',
      constraints: { campaign_slug: /.*/ }
  put '/requested_accounts_campaigns/*campaign_slug/enable_account_requests' => 'requested_accounts_campaigns#enable_account_requests',
      constraints: { campaign_slug: /.*/ }
  put '/requested_accounts_campaigns/*campaign_slug/disable_account_requests' => 'requested_accounts_campaigns#disable_account_requests',
      constraints: { campaign_slug: /.*/ }
  get '/requested_accounts_campaigns/*campaign_slug' => 'requested_accounts_campaigns#index',
      constraints: { campaign_slug: /.*/ }

  put 'requested_accounts' => 'requested_accounts#request_account'
  delete 'requested_accounts/*course_slug/*id/delete' => 'requested_accounts#destroy',
      constraints: { course_slug: /.*/ }
  post 'requested_accounts/*course_slug/create' => 'requested_accounts#create_accounts',
      constraints: { course_slug: /.*/ }
  get 'requested_accounts/*course_slug/enable_account_requests' => 'requested_accounts#enable_account_requests',
      constraints: { course_slug: /.*/ }
  get 'requested_accounts/:course_slug' => 'requested_accounts#show',
      constraints: { course_slug: /.*/ }
  get '/requested_accounts' => 'requested_accounts#index'
  post '/requested_accounts' => 'requested_accounts#create_all_accounts'
  get '/update_username' => 'update_username#index'
  post '/update_username' => 'update_username#update'

  # Copy course from another server
  get 'copy_course' => 'copy_course#index'
  post 'copy_course' => 'copy_course#copy'

  # Change timeslice duration
  get 'timeslice_duration' => 'timeslice_duration#index'
  get 'timeslice_duration/update' => 'timeslice_duration#show'
  post 'timeslice_duration/update' => 'timeslice_duration#update'

  # Manage course flags (admin only)
  get 'course_flags' => 'course_flags#index'
  get 'course_flags/show' => 'course_flags#show'
  post 'course_flags/update' => 'course_flags#update'
  post 'course_flags/enqueue_non_full_update' => 'course_flags#enqueue_non_full_update'

  # Purge one course's timeslices by hand (admin only)
  get 'purge_courses' => 'purge_courses#show'
  post 'purge_courses' => 'purge_courses#purge'

  # Self-enrollment: joining a course by entering a passcode or visiting a url
  get 'courses/:course_id/enroll/(:passcode)' => 'self_enrollment#enroll_self',
      constraints: { course_id: /.*/ }

  # Claim-verification exercise. The exercise page itself is the course SPA:
  # `/courses/*id/verify_claim` is not routed here — it falls through to
  # `courses#show`, and React Router renders the exercise as a nested course
  # route. Only the JSON data endpoints (and the slug-less entry funnel) are
  # served here. These deeper paths are declared before the courses#show
  # catch-all so they win.
  #
  # Exercise state: the student's taken claim (if any) and the articles they
  # can choose from.
  get 'courses/*id/verify_claim/state' => 'claim_verification_exercises#state',
      :as => :verify_claim_state, constraints: { id: /.*/ }, defaults: { format: :json }
  # Annotated article HTML (the article's parsed HTML with cited claims tagged)
  # for the in-viewer claim picker, fetched by the claim-highlighting hook.
  get 'courses/*id/verify_claim/annotated_article' =>
        'claim_verification_exercises#annotated_article',
      :as => :verify_claim_annotated_article, constraints: { id: /.*/ },
      defaults: { format: :json }
  # Take on one of the current round's claims (persist it as the student's
  # assignment); returns the assignment so the SPA can transition without a
  # reload.
  post 'courses/*id/verify_claim/take' => 'claim_verification_exercises#take',
       :as => :take_verify_claim, constraints: { id: /.*/ }, defaults: { format: :json }
  # Check a verdict on the taken claim, returning the feedback; say why the
  # student disagrees with the feedback on a wrong one; and record what they
  # found about the source of a claim they leave for another.
  post 'courses/*id/verify_claim/check' => 'claim_verification_responses#check',
       :as => :check_verify_claim, constraints: { id: /.*/ }, defaults: { format: :json }
  post 'courses/*id/verify_claim/disagree' => 'claim_verification_responses#disagree',
       :as => :disagree_verify_claim, constraints: { id: /.*/ }, defaults: { format: :json }
  post 'courses/*id/verify_claim/skip' => 'claim_verification_responses#skip',
       :as => :skip_verify_claim, constraints: { id: /.*/ }, defaults: { format: :json }
  # The end-of-exercise comments box.
  post 'courses/*id/verify_claim/comments' => 'claim_verification_exercises#comments',
       :as => :verify_claim_comments, constraints: { id: /.*/ }, defaults: { format: :json }
  # Everyone's responses, for the course's instructional staff. The explicit
  # `.json` is mandatory (format: true): the bare path then falls through to
  # courses#show, so `/courses/*id/verify_claim/responses` is an SPA page (the
  # instructor view) while this same path with .json is its data.
  get 'courses/*id/verify_claim/responses' => 'claim_verification_responses#index',
      :as => :verify_claim_responses, format: true,
      constraints: { id: /.*/, format: :json }
  # Slug-less entry (eg from the course-agnostic exercise training module):
  # infers the course and sends the student into its SPA exercise, else asks
  # which course.
  get 'verify_claim' => 'claim_verification_exercises#entry', :as => :verify_claim

  # Courses
  controller :courses do
    get 'courses/*id/manual_update' => 'courses#manual_update',
        :as => :manual_update, constraints: { id: /.*/ }
    post 'courses/*id/notify_untrained' => 'courses#notify_untrained',
        :as => :notify_untrained, constraints: { id: /.*/ }
    put 'courses/*id/needs_update' =>  'courses#needs_update',
        :as => :needs_update, constraints: { id: /.*/ }
    get 'courses/*id/ores_plot' =>  'ores_plot#course_plot',
        constraints: { id: /.*/ }
    get 'courses/*id/refresh_ores_data' =>  'ores_plot#refresh_ores_data',
        :as => :refresh_ores_data, constraints: { id: /.*/ }
    get 'courses/*id/check' => 'courses#check',
        :as => :check, constraints: { id: /.*/ }
    get 'courses/search.json' => 'courses#search'
    match 'courses/*id/campaign' => 'courses#list',
          constraints: { id: /.*/ }, via: [:post, :delete]
    match 'courses/*id/tag' => 'courses#tag',
          constraints: { id: /.*/ }, via: [:post, :delete]
    match 'courses/*id/user' => 'users/enrollment#index',
          constraints: { id: /.*/ }, via: [:post, :delete]

    # show-type actions: first all the specific json endpoints,
    # then the catchall show endpoint
    get 'courses/:slug/course.json' => 'courses#course',
        constraints: { slug: /.*/ }
    get 'courses/:slug/articles.json' => 'courses#articles',
        constraints: { slug: /.*/ }
    get 'courses/:slug/users.json' => 'courses#users',
        constraints: { slug: /.*/ }
    get 'courses/:slug/assignments.json' => 'courses#assignments',
        constraints: { slug: /.*/ }
    get 'courses/:slug/campaigns.json' => 'courses#campaigns',
        constraints: { slug: /.*/ }
    get 'courses/:slug/categories.json' => 'courses#categories',
        constraints: { slug: /.*/ }
    get 'courses/:slug/tags.json' => 'courses#tags',
        constraints: { slug: /.*/ }
    get 'courses/:slug/timeline.json' => 'courses#timeline',
        constraints: { slug: /.*/ }
    get 'courses/:slug/uploads.json' => 'courses#uploads',
        constraints: { slug: /.*/ }
    get 'courses/:slug/alerts.json' => 'courses#alerts',
        constraints: { slug: /.*/ }
    get 'courses/:slug/lms_integration_status.json' => 'lms_integration_status#show',
        constraints: { slug: /.*/ }
    get 'courses/:slug/assignment_progress.json' => 'courses/assignment_progress#index',
        constraints: { slug: /.*/ }
    get 'courses/:slug/assignment_progress.csv' => 'courses/assignment_progress#csv',
        constraints: { slug: /.*/ }
    # Admin-only Scholars & Scientists application form settings, declared
    # before the courses#show catch-all. See CourseApplicationFormsController.
    get 'courses/:slug/application_form' => 'course_application_forms#edit',
        constraints: { slug: /.*/ }
    patch 'courses/:slug/application_form' => 'course_application_forms#update',
          constraints: { slug: /.*/ }
    # Scholars & Scientists applications. GET /courses/<slug>/apply is the
    # course page itself (the courses#show catch-all), where an application
    # card sits at the top; the form is its own page. See
    # CourseApplicationsController.
    get 'courses/:slug/apply/form' => 'course_applications#show',
        constraints: { slug: /.*/ }
    post 'courses/:slug/apply' => 'course_applications#create',
         constraints: { slug: /.*/ }
    # Admin-only review of a course's applications. See CourseApplicationReviewsController.
    get 'courses/:slug/applications' => 'course_application_reviews#index',
        constraints: { slug: /.*/ }
    get 'courses/:slug/applications/:id' => 'course_application_reviews#show',
        constraints: { slug: /.*/, id: /\d+/ }
    patch 'courses/:slug/applications/:id' => 'course_application_reviews#update',
          constraints: { slug: /.*/, id: /\d+/ }
    delete 'courses/:slug/applications/:id' => 'course_application_reviews#destroy',
           constraints: { slug: /.*/, id: /\d+/ }
    post 'courses/:slug/applications/:id/accept' => 'course_application_reviews#accept',
         constraints: { slug: /.*/, id: /\d+/ }
    post 'courses/:slug/applications/:id/decline' => 'course_application_reviews#decline',
         constraints: { slug: /.*/, id: /\d+/ }
    # The unlisted LTI 1.1 credentials page, declared before the courses#show
    # catch-all so it wins. Nothing in the interface links to it; Wiki
    # Education shares the URL with beta instructors who need the 1.1 path.
    # See CourseCanvasCredentialsController.
    get 'courses/:slug/canvas' => 'course_canvas_credentials#show',
        constraints: { slug: /.*/ }
    post 'courses/:slug/canvas' => 'course_canvas_credentials#create',
         constraints: { slug: /.*/ }
    get 'courses/:school/:titleterm(/:_subpage(/:_subsubpage(/:_subsubsubpage)))' => 'courses#show',
        :as => 'show',
        constraints: {
          school: /[^\/]*/,
          titleterm: /[^\/]*/,
          _subsubsubpage: /.*/
        }

    get '/courses/classroom_program_students.json',
        to: 'courses#classroom_program_students_json',
        as: :classroom_program_students
    get '/courses/classroom_program_students_and_instructors.json',
        to: 'courses#classroom_program_students_and_instructors_json',
        as: :classroom_program_students_and_instructors
    get '/courses/fellows_cohort_students.json',
        to: 'courses#fellows_cohort_students_json',
        as: :fellows_cohort_students
    get '/courses/fellows_cohort_students_and_instructors.json',
        to: 'courses#fellows_cohort_students_and_instructors_json',
        as: :fellows_cohort_students_and_instructors

    post '/courses/:slug/students/add_to_watchlist', to: 'courses/watchlist#add_to_watchlist', as: 'add_to_watchlist',
        constraints: { slug: /.*/ }
    delete 'courses/:slug/delete_from_campaign' => 'courses/delete_from_campaign#delete_course_from_campaign', as: 'delete_from_campaign',
      constraints: {
        slug: /.*/
      }
    get 'embed/course_stats/:school/:titleterm(/:_subpage(/:_subsubpage))' => 'embed#course_stats',
    constraints: {
        school: /[^\/]*/,
        titleterm: /[^\/]*/
    }

    post 'clone_course/:id' => 'course_clone#clone', as: 'course_clone'
    post 'courses/:id/update_syllabus' => 'courses/syllabuses#update'
    delete 'courses/:id/delete_all_weeks' => 'courses#delete_all_weeks',
      constraints: {
        id: /.*/
      }
    get 'find_course/:course_id' => 'courses#find'
  end

  # Course Notes
  resources :admin_course_notes, only: [:show, :create, :update, :destroy],
                                 constraints: { id: /\d+/ }

  # The real title and institution of a privacy-mode course. Admin-only.
  get 'confidential_course_details/:course_id' => 'confidential_course_details#show',
      constraints: { course_id: /\d+/ }
  put 'confidential_course_details/:course_id' => 'confidential_course_details#update',
      constraints: { course_id: /\d+/ }

  # Categories
  post 'categories' => 'categories#add_categories'
  delete 'categories' => 'categories#remove_category'
  get 'categories/:id' => 'categories#category'

  get 'lookups/campaign(.:format)' => 'lookups#campaign'
  get 'lookups/tag(.:format)' => 'lookups#tag'

  # Timeline
  resources :courses, only: [:create, :show, :update, :destroy], constraints: { id: /.*/ }
  resources :weeks, only: [:destroy]
  resources :blocks, only: [:destroy]
  post 'courses/:course_id/timeline' => 'timeline#update_timeline',
       constraints: { course_id: /.*/ }

  post 'articles/:article_id/revision_score' => 'articles#revision_score'
  get 'articles/details' => 'articles#details'
  post 'articles/status' => 'articles#update_tracked_status'

  resources :courses_users, only: [:index]
  resources :alerts, only: [:create] do
    member do
      get 'resolve'
      put 'resolve'
    end
    collection do
      post 'notify_instructors'
    end
  end

  get 'alert_followup/:id' => 'alert_followup#show'
  post 'alert_followup/:id' => 'alert_followup#update'

  put 'greeting' => 'greeting#greet_course_students'

  # Article Finder
  get 'article_finder' => 'article_finder#index'

  # Reports and analytics
  get 'analytics(/*any)' => 'analytics#index'
  post 'analytics(/*any)' => 'analytics#results'
  get 'usage' => 'analytics#usage'
  get 'ungreeted' => 'analytics#ungreeted'
  get 'tagged_courses_csv/:tag' => 'analytics#tagged_courses_csv'
  get 'mentor_requests_csv' => 'analytics#mentor_requests_csv'
  get 'mentor_volunteers_csv' => 'analytics#mentor_volunteers_csv'
  get 'all_courses_csv' => 'analytics#all_courses_csv'
  get 'all_courses' => 'analytics#all_courses'
  get 'all_campaigns' => 'analytics#all_campaigns'
  get 'system_stats' => 'system_stats#index'
  get 'system_stats/wiki_trends' => 'system_stats#wiki_trends'
  get 'system_stats/facilitators' => 'system_stats#facilitators'
  # Scholars & Scientists report cards (admin-only, Wiki Education Dashboard only)
  get 'report_cards' => 'report_cards#index'
  get 'report_cards/:campaign_slug' => 'report_cards#show'
  # Courses that have installed the Canvas (LTI) integration (admin-only)
  get 'lti_integrations' => 'lti_integrations#index'

  # Reports generated in background
  # Course reports
  get 'course_csv' => 'reports#course_csv'
  get 'course_uploads_csv' => 'reports#course_uploads_csv'
  get 'course_students_csv' => 'reports#course_students_csv'
  get 'course_articles_csv' => 'reports#course_articles_csv'
  get 'course_wikidata_csv' => 'reports#course_wikidata_csv'
  get 'course_retention_csv' => 'reports#course_retention_csv'
  get "all_courses_and_instructors_csv" => "reports#all_courses_and_instructors_csv"
  get 'system_csv' => 'reports#system_csv'
  get 'system_daily_stats_csv' => 'reports#system_daily_stats_csv'

  # Campaign reports
  get 'campaigns/:slug/students' => 'reports#campaign_students_csv'
  get 'campaigns/:slug/instructors' => 'reports#campaign_instructors_csv'
  get 'campaigns/:slug/courses' => 'reports#campaign_courses_csv'
  get 'campaigns/:slug/articles_csv' => 'reports#campaign_articles_csv'
  get 'campaigns/:slug/all_csv' => 'reports#campaign_all_csv'
  get 'campaigns/:slug/wikidata' => 'reports#campaign_wikidata_csv'

  # Campaigns
  get 'campaigns/current/alerts' => 'campaigns#current_alerts', defaults: { format: 'html' }
  resources :campaigns, param: :slug, except: :show do
    member do
      get 'overview'
      get 'programs'
      get 'articles'
      get 'users'
      get 'assignments'
      get 'ores_plot'
      get 'alerts'
      put 'add_organizer'
      put 'remove_organizer'
      put 'remove_course'
      get 'active_courses'
    end
  end

  get 'campaigns/statistics.json' => 'campaigns#statistics'
  get 'campaigns/featured_campaigns' => 'campaigns#featured_campaigns'
  get 'campaigns/:slug.json',
      controller: :campaigns,
      action: :show
  get 'campaigns/:slug', to: redirect('campaigns/%{slug}/programs')
  get 'campaigns/:slug/ores_data.json' =>  'ores_plot#campaign_plot'
  get 'current_term(/:subpage)' => 'campaigns#current_term'
  get 'campaigns/:slug/refresh' => 'campaigns#refresh_stats'

  # Courses by tag
  resources :tagged_courses, param: :tag, only: [:index] do
    member do
      get 'programs'
      get 'articles'
      get 'alerts'
    end
  end

  # Custom JSON route for tagged courses stats
  get 'tagged_courses/:tag.json',
    controller: :tagged_courses,
    action: :stats

  # Recent Activity
  get 'recent-activity(/*any)' => 'recent_activity#index', as: :recent_activity

  get 'revision_analytics/recent_uploads',
      controller: 'revision_analytics',
      action: 'recent_uploads'

  # Revision Feedback
  get '/revision_feedback' => 'revision_feedback#index'

  # Wizard
  get 'wizards' => 'wizard#wizard_index'
  get 'wizards/:wizard_id' => 'wizard#wizard'
  get 'wizards/:wizard_id/blocks' => 'wizard#wizard_blocks'
  post 'courses/:course_id/wizard/:wizard_id' => 'wizard#submit_wizard',
       constraints: { course_id: /.*/ }
  post 'courses/:course_id/sandbox_mode' => 'sandbox_mode#update',
       constraints: { course_id: /.*/ }

  # Training
  get 'training' => 'training#index'
  get 'training/:library_id' => 'training#show', as: :training_library
  get 'training/:library_id/:module_id' => 'training#training_module', as: :training_module
  get 'training_modules_users' => 'training_modules_users#index'
  post 'training_modules_users' => 'training_modules_users#create_or_update'
  post 'training_modules_users/exercise' => 'training_modules_users#mark_exercise_complete'
  post 'training_modules_users/verify_exercise_article' => 'training_modules_users#verify_exercise_article'
  get 'reload_trainings' => 'training#reload'

  get 'training_status' => 'training_status#show'
  get 'user_training_status' => 'training_status#user'

  # for React
  get 'training/:library_id/:module_id(/*any)' => 'training#slide_view'

  # API for slides for a module
  get 'training_modules' => 'training_modules#index'
  get 'training_module' => 'training_modules#show'

  # To find training modules by id
  get 'find_training_module/:module_id' => 'training_modules#find'

  # To find individual slides by id
  get 'find_training_slide/:slide_id' => 'training#find_slide'

  # Training module composer (admin-only): compose new training modules as
  # yml-file drafts, then export as a zip of production-layout files. Drafts
  # copied from an existing module export only the files that changed.
  get 'training_module_drafts' => 'training_module_drafts#index'
  post 'training_module_drafts' => 'training_module_drafts#create'
  # Static subpaths must come before the :slug-parameterized routes so they
  # aren't captured as draft slugs.
  get 'training_module_drafts/existing_slide_slugs' => 'training_module_drafts#existing_slide_slugs'
  post 'training_module_drafts/parse_paste' => 'training_module_drafts#parse_paste'
  get 'training_module_drafts/existing_modules' => 'training_module_drafts#existing_modules'
  post 'training_module_drafts/copy' => 'training_module_drafts#copy'
  get 'training_module_drafts/:slug/export' => 'training_module_drafts#export',
      constraints: { slug: %r{[^/.]+} }, as: :export_training_module_draft
  get 'training_module_drafts/:slug/collisions' => 'training_module_drafts#collisions',
      constraints: { slug: %r{[^/.]+} }
  get 'training_module_drafts/:slug' => 'training_module_drafts#show',
      constraints: { slug: %r{[^/.]+} }
  patch 'training_module_drafts/:slug' => 'training_module_drafts#update',
        constraints: { slug: %r{[^/.]+} }
  put 'training_module_drafts/:slug' => 'training_module_drafts#update',
      constraints: { slug: %r{[^/.]+} }
  delete 'training_module_drafts/:slug' => 'training_module_drafts#destroy',
         constraints: { slug: %r{[^/.]+} }

  # Misc
  # get 'courses' => 'courses#index'
  get 'explore' => 'explore#index'
  get 'unsubmitted_courses' => 'unsubmitted_courses#index'
  get 'active_courses' => 'active_courses#index'
  get '/courses_by_wiki/:language.:project(.org)' => 'courses_by_wiki#show'

    # LTI
  # Public installation guide (a rendered docs/ Markdown page, not part of the
  # launch flow and not behind the canvas_integration feature gate).
  get 'lti/guide' => 'about_this_site#canvas_integration_guide'
  # The short, illustrated instructor page: installing the LTI 1.1 tool in one
  # course without an admin. Same gate and rendering as the main guide.
  get 'lti/guide/instructors' => 'about_this_site#canvas_instructor_guide'
  # LTI 1.1 tool configuration XML for Canvas's "By URL" install (public; gated
  # on the legacy-launch flags inside the controller). See LtiConfigController.
  get 'lti/legacy/config' => 'lti_config#legacy', defaults: { format: :xml }
  # Where Canvas posts an LTI 1.1 launch. We terminate these ourselves rather
  # than through LTIAAS, so the consumer keys are ours to issue and revoke.
  # See LtiLegacyLaunchesController.
  post 'lti/legacy/launch' => 'lti_legacy_launches#create'
  get 'lti' => 'lti_launch#launch'
  get 'lti/connect_course' => 'lti_launch#connect_course'
  get 'lti/assignment_view' => 'lti_launch#assignment_view'
  get 'lti/deep_link' => 'lti_launch#deep_link'
  post 'lti/deep_link/select' => 'lti_launch#deep_link_select'
  post 'lti/setup' => 'lti_launch#complete_setup'
  post 'lti/sync_grades' => 'lti_launch#sync_grades'
  # Connecting a Dashboard account to an LMS identity is a decision the user
  # makes, not a side effect of arriving with a session — hence a POST of its own
  # rather than something a launch does. See LtiLaunchController#connect_identity.
  post 'lti/connect_identity' => 'lti_launch#connect_identity'

  # frequenty asked questions
  resources :faq do
    member do
      get 'handle_special_faq_query'  # Defines a route for a specific FAQ instance
    end
  end
  get '/faq_topics' => 'faq_topics#index'
  get '/faq_topics/new' => 'faq_topics#new'
  post '/faq_topics' => 'faq_topics#create'
  get '/faq_topics/:slug/edit' => 'faq_topics#edit'
  post '/faq_topics/:slug' => 'faq_topics#update'
  delete '/faq_topics/:slug' => 'faq_topics#delete'

  # Authenticated users root to the courses dashboard
  authenticated :user do
    root to: "dashboard#index", as: :courses_dashboard
  end

  get 'dashboard' => 'dashboard#index'
  get 'my_account' => 'dashboard#my_account'

  # Unauthenticated users root to the home page
  root to: 'home#index'

  # Surveys
  mount Rapidfire::Engine => "/surveys/rapidfire", :as => 'rapidfire'
  get '/surveys/results' => 'surveys#results_index', as: 'results'
  resources :survey_assignments, path: 'surveys/assignments'
  post '/survey_assignments/:id/send_test_email' => 'survey_assignments#send_test_email', as: 'send_test_email'
  put '/surveys/question_position' => 'questions#update_position'
  get '/survey/results/:id' => 'survey_results#results', as: 'survey_results'
  get '/survey/question/results/:id' => 'questions#results', as: 'question_results'
  get '/surveys/question_group_question/:id' => 'questions#question'
  get '/surveys/:id/question_group' => 'surveys#edit_question_groups', :as => "edit_question_groups"
  post '/surveys/question_group/clone/:id' => 'surveys#clone_question_group'
  post '/surveys/question/clone/:id' => 'surveys#clone_question'
  post '/surveys/update_question_group_position' => 'surveys#update_question_group_position'
  resources :surveys
  get '/surveys/:id/optout' => 'surveys#optout', as: 'optout'
  get '/surveys/select_course/:id' => 'surveys#course_select'
  put '/survey_notification' => 'survey_notifications#update'
  post '/survey_notification/create' => 'survey_assignments#create_notifications', as: 'create_notifications'
  post '/survey_notification/send' => 'survey_assignments#send_notifications', as: 'send_notifications'
  post '/survey/start' => 'survey_sessions#start'
  put '/survey/complete' => 'survey_sessions#complete'
  get '/survey/responses' => 'survey_responses#index'
  delete '/survey/responses/:id/delete' => 'survey_responses#delete'

  # Onboarding
  get 'onboarding(/*any)' => 'onboarding#index', as: :onboarding
  put 'onboarding/onboard' => 'onboarding#onboard', as: :onboard
  put 'onboarding/supplementary' => 'onboarding#supplementary', as: :supplementary

  # Update Locale Preference
  post '/update_locale/:locale' => 'users/locale#update_locale', as: :update_locale
  get '/update_locale/:locale' => 'users/locale#update_locale'

  # Route aliases for React frontend
  get '/course_creator(/*any)' => 'dashboard#index', as: :course_creator

  get '/feedback' => 'feedback_form_responses#new', as: :feedback
  get '/feedback_form_responses' => 'feedback_form_responses#index'
  get '/feedback_form_responses/:id' => 'feedback_form_responses#show', as: :feedback_form_response
  post '/feedback_form_responses' => 'feedback_form_responses#create'
  get '/feedback/confirmation' => 'feedback_form_responses#confirmation'

  # Salesforce
  if Features.wiki_ed?
    put '/salesforce/link/:course_id' => 'salesforce#link'
    put '/salesforce/update/:course_id' => 'salesforce#update'
    post '/salesforce/create_media' => 'salesforce#create_media'
  end

  # Wikimedia Event Center
  post '/wikimedia_event_center/confirm_event_sync' => 'wikimedia_event_center#confirm_event_sync'
  post '/wikimedia_event_center/update_event_participants' => 'wikimedia_event_center#update_event_participants'
  post '/wikimedia_event_center/unsync_event' => 'wikimedia_event_center#unsync_event'

  # Experiments
  namespace :experiments do

    # Generic opt-in research experiments (e.g. the Fall 2026 study). The
    # invitation lookup is slug-less (it discovers the active experiment for the
    # course); opting in/out carries the experiment slug.
    get 'courses/:course_id/invitation' => 'opt_in#show'
    post ':experiment_slug/courses/:course_id/opt_in' => 'opt_in#opt_in'
    post ':experiment_slug/courses/:course_id/opt_out' => 'opt_in#opt_out'

    # Standalone instructor opt-in page, reached from invitation emails sent to
    # instructors whose courses never went through the assignment wizard. The
    # instructor's choice applies to all their eligible courses at once.
    get ':experiment_slug/instructor_optin' => 'instructor_opt_in#show'
    post ':experiment_slug/instructor_optin/opt_in' => 'instructor_opt_in#opt_in'
    post ':experiment_slug/instructor_optin/opt_out' => 'instructor_opt_in#opt_out'

    # Admin page for opting a student out of one experiment by username.
    get ':experiment_slug/student_opt_out' => 'student_opt_out#show'
    post ':experiment_slug/student_opt_out' => 'student_opt_out#opt_out'
  end

  resources :admin, only: [:index]
  get 'admin/health' => 'process_health#index', as: :process_health
  resources :alerts_list, only: [:index, :show]
  resources :revision_ai_scores_stats, only: [:index]

  # AI alerts stats
  get 'ai_edit_alerts_stats/select_campaign' => 'ai_edit_alerts_stats#select_campaign'
  post 'ai_edit_alerts_stats/choose_campaign' => 'ai_edit_alerts_stats#choose_campaign'
  get 'ai_edit_alerts_stats' => 'ai_edit_alerts_stats#redirect_to_default', constraints: { format: 'html' }
  get 'ai_edit_alerts_stats/:campaign_slug' => 'ai_edit_alerts_stats#index'
  resources :ai_edit_alerts_stats, only: [:index]

  # Claim verification admin (harvest the claim pool + watch progress)
  get 'claim_verification' => 'claim_verification#index'
  get 'claim_verification/status' => 'claim_verification#status'
  post 'claim_verification/harvest' => 'claim_verification#harvest'

  # AI detector comparison data (public, Wiki Ed only)
  get 'detector_comparison' => 'detector_comparison#index'
  get 'detector_comparison/editions/:edition' => 'detector_comparison#index',
      constraints: { edition: /\d{4}-\d{2}/ }
  get 'detector_comparison/topics' => 'detector_comparison#topics'
  get 'detector_comparison/known_human' => 'detector_comparison#known_human'
  get 'detector_comparison/short_texts' => 'detector_comparison#short_texts'
  get 'detector_comparison/units/:id' => 'detector_comparison#unit'
  get 'detector_comparison/topics/:topic' => 'detector_comparison#topic'

  # AI tools for admins
  resources :article_audits, only: %i[index show create] do
    post :rerun_check, on: :member
    put :finding_feedback, on: :member
    get :feedback, on: :collection
  end

  get 'ai_tools' => 'ai_tools#show'
  post 'ai_tools/compare_ai_detectors' => 'ai_tools#compare_ai_detectors'
  resources :hallucination_checks, only: %i[create show], path: 'ai_tools/hallucination_checks'

  namespace :mass_email do
    get 'term_recap' => 'term_recap#index'
    post 'term_recap/send' => 'term_recap#send_recap_emails'
  end

  get '/redirect/sandbox/:sandbox' => 'redirects#sandbox'

  resources :settings, only: [:index]

  authenticate :user, lambda { |u| u.admin? } do
    post '/tickets/reply' => 'tickets#reply', format: false
    post '/tickets/notify_owner' => 'tickets#notify_owner', format: false
    get '/tickets/search' => 'tickets#search', format: false
    get '/tickets/*dashboard' => 'tickets#dashboard', format: false
    mount TicketDispenser::Engine, at: "/td"
  end

  require 'sidekiq_unique_jobs/web'
  require 'sidekiq/cron/web'
  authenticate :user, lambda { |u| u.admin? } do
    mount Sidekiq::Web => '/sidekiq'
  end

  # Backup system
  namespace :system do
    get 'can_start_backup.json' => 'backups#can_start_backup'
  end

  get '/mailer_previews' => 'mailer_previews#index'

  get '/private_information' => 'about_this_site#private_information'
  get '/accessibility' => 'about_this_site#accessibility'
  get '/hecvat' => 'about_this_site#hecvat'
  get '/metrics' => 'about_this_site#metrics'
  get '/styleguide' => 'styleguide#index'

  get '/status' => 'system_status#index'

  # Errors
  match '/404', to: 'errors#file_not_found', via: :all
  match '/422', to: 'errors#unprocessable', via: :all
  match '/599', to: 'errors#login_error', via: :all
  match '/500', to: 'errors#internal_server_error', via: :all

end
