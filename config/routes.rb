Rails.application.routes.draw do
  get 'blog', to: 'posts#index'
  get 'posts/:id/prev_nek', to: 'posts#prev_nek', as: 'prev_nek'
  get 'privacy', to: 'application#privacy'
  get 'contact', to: 'application#contact'
  patch "design-preview", to: "design_previews#update", as: :design_preview
  get "about", to: "pages#about", as: :about_page
  get "press", to: "pages#press", as: :press_page
  get "newsletter", to: "pages#newsletter", as: :newsletter_page
  get "reviews", to: "reviews#index", as: :reviews_page
  get "reviews/:id", to: "reviews#show", as: :review_page, constraints: { id: /\d+/ }
  get "faq", to: "pages#faq", as: :faq_page
  resources :landing, only: [:index] do
    collection do
      post :submit
      get :download
    end
  end
  root to: "home#show"

  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?

  # Job queue dashboard — before Comfy's /admin catch-all so it isn't intercepted.
  # Auth is enforced by MissionControlBaseController (Comfy admin credentials).
  mount MissionControl::Jobs::Engine, at: "/admin/jobs"

  # Copypasta'd from the Mailkick gem. Mailkick already inserts these routes at
  # the end of this file's routes ... but turns out if they're *after* Comfy's
  # routes, Comfy intercepts Mailkick's routes and b0rks.
  # 
  # But place these routes *before* Comfy's routes, like so, and all is well.
  #
  unless respond_to?(:has_named_route?) && has_named_route?("mailkick")
    mount Mailkick::Engine => "/mailkick" if Mailkick.mount
  end
  Mailkick::Engine.routes.draw do
    resources :subscriptions, only: [:show] do
      match :unsubscribe, on: :member, via: [:get, :post]
      get :subscribe, on: :member
    end
  end

  get 'the-sex-commandos-thwart-the-third-vaginal-apocalypse',
    to: 'application#apocalypse',
    as: 'apocalypse'
  get 'the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar',
    to: 'application#phwoar',
    as: 'phwoar'
  get 'the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-two-the-soviet-sluts-superb',
    to: 'application#superb',
    as: 'superb'
  get 'the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-three-the-cervical-supremacy',
    to: 'application#supremacy',
    as: 'supremacy'
  get 'the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-four-the-praetorian-prostitutes',
    to: 'application#praetorian',
    as: 'praetorian'

  get 'apocalypse',
    to: redirect('the-sex-commandos-thwart-the-third-vaginal-apocalypse')
  get 'apocalypse/1-raw-phwoar',
    to: redirect('the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar')
  get 'apocalypse/2-soviet-sluts-superb',
    to: redirect('the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-two-the-soviet-sluts-superb')
  get 'apocalypse/3-cervical-supremacy',
    to: redirect('the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-three-the-cervical-supremacy')
  get 'apocalypse/4-praetorian-prostitutes',
    to: redirect('the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-four-the-praetorian-prostitutes')

  get 'blog/:year/:month/:slug', to: 'posts#show', constraints: { year: /\d{4}/, month: /\d{1,2}/ }, as: :public_blog_post

  # The tech blog: posts tagged Tech, in a layout of their own.
  get "work", to: "work#index", as: :work
  get "work/feed", to: "work#feed", as: :work_feed, defaults: { format: :rss }
  get "work/:year/:month/:slug", to: "work#show", constraints: { year: /\d{4}/, month: /\d{1,2}/ }, as: :work_post

  scope module: :comfy, as: :comfy do
    scope module: :admin do
      # Passkey sign-in (see AdminSession / AdminAuthentication).
      get    "admin/sign-in",         to: "sessions#new",     as: :admin_sign_in
      post   "admin/sign-in/options", to: "sessions#options", as: :admin_sign_in_options
      post   "admin/sign-in",         to: "sessions#create"
      delete "admin/sign-out",        to: "sessions#destroy", as: :admin_sign_out
      get    "admin/recover",         to: "sessions#recover", as: :admin_recover

      get    "admin/passkeys",         to: "passkeys#index",   as: :admin_passkeys
      post   "admin/passkeys/options", to: "passkeys#options", as: :admin_passkey_options
      post   "admin/passkeys",         to: "passkeys#create"
      delete "admin/passkeys/:id",     to: "passkeys#destroy", as: :admin_passkey

      resource :substack_sync_config,
               as: :admin_substack_sync_config,
               path: "admin/substack-sync",
               only: %i[edit update] do
        post :recapture
        post :sync_all
        post :check_connection
        post :dismiss_pending_publish
        post :clear_pending_publishes
        post :lookup_sections
      end
      resources :substack_publications,
                as: :admin_substack_publications,
                path: "admin/substack-publications",
                only: %i[edit update] do
        post :recapture, on: :member
      end

      resource :bluesky_sync_config,
               as: :admin_bluesky_sync_config,
               path: "admin/bluesky-sync",
               only: %i[edit update]

      get  "admin/reply-drafter",          to: "reply_drafter#show",     as: :admin_reply_drafter
      post "admin/reply-drafter/generate", to: "reply_drafter#generate", as: :admin_reply_drafter_generate

      get "admin/solid-queue", to: "solid_queue#show", as: :admin_solid_queue

      get    "admin/reply-tracker",     to: "reply_tracker#index",   as: :admin_reply_tracker
      post   "admin/reply-tracker/log", to: "reply_tracker#create",  as: :admin_reply_tracker_log
      delete "admin/reply-tracker/:id", to: "reply_tracker#destroy", as: :admin_reply_tracker_delete

      get    "admin/quotations",              to: "quotations#index",        as: :admin_quotations
      post   "admin/quotations",              to: "quotations#create"
      post   "admin/quotations/sync-reviews", to: "quotations#sync_reviews", as: :sync_reviews_admin_quotations
      post   "admin/quotations/sync-all-reviews", to: "quotations#sync_all_reviews", as: :sync_all_reviews_admin_quotations
      put    "admin/quotations/reorder",      to: "quotations#reorder",      as: :reorder_admin_quotations
      patch  "admin/quotations/page-size",    to: "quotations#update_page_size", as: :page_size_admin_quotations
      get    "admin/quotations/:id/edit",     to: "quotations#edit",         as: :edit_admin_quotation
      patch  "admin/quotations/:id",      to: "quotations#update"
      delete "admin/quotations/:id",      to: "quotations#destroy", as: :admin_quotation

      resources :tags, as: :admin_tags, path: "admin/tags", except: %i[show]
      resources :substack_users, as: :admin_substack_users, path: "admin/substack-users", except: %i[show]
      get  "admin/subscription-cleanup",         to: "substack_subscriptions#index",   as: :admin_substack_subscriptions
      post "admin/subscription-cleanup/import",  to: "substack_subscriptions#import",  as: :import_admin_substack_subscriptions
      post "admin/subscription-cleanup/recheck", to: "substack_subscriptions#recheck", as: :recheck_admin_substack_subscriptions
      post "admin/subscription-cleanup/subscribe-back", to: "substack_subscriptions#subscribe_back", as: :subscribe_back_admin_substack_subscriptions
      post "admin/subscription-cleanup/:id/unsubscribe", to: "substack_subscriptions#unsubscribe", as: :unsubscribe_admin_substack_subscription
      get  "admin/substack-favourites",                   to: "substack_favourites#index",   as: :admin_substack_favourites
      post "admin/substack-favourites",                   to: "substack_favourites#create",  as: :create_admin_substack_favourite
      post "admin/substack-favourites/refresh",           to: "substack_favourites#refresh", as: :refresh_admin_substack_favourites
      post "admin/substack-favourites/scan",              to: "substack_favourites#scan",    as: :scan_admin_substack_favourites
      post "admin/substack-favourites/:id/remove",        to: "substack_favourites#remove",  as: :remove_admin_substack_favourite
      post "admin/substack-favourites/items/:id/dismiss", to: "substack_favourites#dismiss", as: :dismiss_admin_substack_favourite_item

      get  "admin/substack-blizzard",             to: "substack_blizzard#index",       as: :admin_substack_blizzard
      post "admin/substack-blizzard/repost/tick",    to: "substack_blizzard#repost_tick",    as: :admin_substack_blizzard_repost_tick
      get  "admin/substack-blizzard/repost/preview", to: "substack_blizzard#repost_preview", as: :admin_substack_blizzard_repost_preview
      get  "admin/substack-blizzard/quotation/preview", to: "substack_blizzard#quotation_preview", as: :admin_substack_blizzard_quotation_preview
      post "admin/substack-blizzard/repost/confirm", to: "substack_blizzard#repost_confirm", as: :admin_substack_blizzard_repost_confirm
      post "admin/substack-blizzard/settings",       to: "substack_blizzard#update_settings", as: :admin_substack_blizzard_settings
      post "admin/substack-blizzard/odds",           to: "substack_blizzard#update_odds",     as: :admin_substack_blizzard_odds
      post "admin/substack-blizzard/backfill-all",  to: "substack_blizzard#backfill_all",  as: :admin_substack_blizzard_backfill_all
      post "admin/substack-blizzard/backfill-unattached", to: "substack_blizzard#backfill_unattached", as: :admin_substack_blizzard_backfill_unattached
      post "admin/substack-blizzard/notes-json",    to: "substack_blizzard#update_notes_json", as: :admin_substack_blizzard_notes_json
      post "admin/substack-blizzard/refresh-likes",  to: "substack_blizzard#refresh_likes",  as: :admin_substack_blizzard_refresh_likes
      get  "admin/substack-blizzard/job-progress",   to: "substack_blizzard#job_progress",   as: :admin_substack_blizzard_job_progress
      post "admin/substack-blizzard/backfill-post", to: "substack_blizzard#backfill_post", as: :admin_substack_blizzard_backfill_post
      post "admin/substack-blizzard/add-note",    to: "substack_blizzard#add_note",    as: :admin_substack_blizzard_add_note
      post "admin/substack-blizzard/record-and-reseed", to: "substack_blizzard#record_and_reseed", as: :admin_substack_blizzard_record_and_reseed
      post "admin/substack-blizzard/schedule-note", to: "substack_blizzard#schedule_note", as: :admin_substack_blizzard_schedule_note
      post "admin/substack-blizzard/schedule-fill", to: "substack_blizzard#schedule_fill", as: :admin_substack_blizzard_schedule_fill
      delete "admin/substack-blizzard/scheduled/:id", to: "substack_blizzard#cancel_scheduled", as: :admin_substack_blizzard_scheduled_note
      get  "admin/substack-blizzard/next-repost-suggestion", to: "substack_blizzard#next_repost_suggestion", as: :admin_substack_blizzard_next_repost_suggestion
      get  "admin/substack-blizzard/next-slot", to: "substack_blizzard#next_slot", as: :admin_substack_blizzard_next_slot
    end
  end

  comfy_route :blog_admin, path: 'admin'
  comfy_route :blog, path: "blog"

  # Ensure that this route is defined last
  #comfy_route :cms_admin, path: 'admin'
  comfy_route_cms_admin

  # Comfy CMS catch-all route with constraint to exclude /rails/* paths
  # ActiveStorage routes are automatically loaded by Rails as an engine
  # This constraint prevents CMS from intercepting them
  class ComfyCmsConstraint
    def matches?(request)
      # Allow CMS to handle everything EXCEPT /rails/* paths
      !request.path.start_with?('/rails/')
    end
  end

  # Manually define CMS routes instead of using comfy_route to apply constraint
  constraints(ComfyCmsConstraint.new) do
    get '(*cms_path)', to: 'comfy/cms/content#show', as: :comfy_cms_render_page
  end

  # For details on the DSL available within this file, see https://guides.rubyonrails.org/routing.html
end
