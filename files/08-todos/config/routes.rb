Rails.application.routes.draw do
  resource :session, only: %i[new create destroy]
  resource :preferences, only: %i[edit update]
  resource :theme, only: :update
  namespace :planner do
    resource :calendar, only: :show
    resource :agenda, only: :show
    resource :schedule, only: :show
    resources :events, except: :index
    resources :tasks, except: :index
    resources :todos do
      resource :position, only: :update
    end
    resources :items, only: [] do
      resource :completion, only: :update
      resource :state, only: :update
    end
  end

  namespace :admin do
    resources :users, except: %i[show destroy]
    resource :theme, only: :show
  end
  mount Lookbook::Engine, at: "/lookbook" if Rails.env.development?

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", :as => :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "home#show"
end
