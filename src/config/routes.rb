Rails.application.routes.draw do
  get 'manifest.webmanifest', to: 'pwa#manifest', defaults: { format: :json }
  get 'sw.js', to: 'pwa#service_worker', defaults: { format: :js }
  get 'openapi.json', to: 'api/docs#openapi', defaults: { format: :json }

  namespace :api do
    get 'docs', to: 'docs#show'

    namespace :v1 do
      resources :calculations, only: [:create]
    end
  end

  post 'calculations/claim', to: 'calculation_links#create', as: :claim_calculation
  get 'calculations/:token', to: 'calculation_links#show', as: :calculation_link

  # For details on the DSL available within this file, see https://guides.rubyonrails.org/routing.html
  scope "(:locale)", locale: /#{I18n.available_locales.join("|")}/ do
    get 'session_header', to: 'session_headers#show'
    get 'csrf_token', to: 'csrf_tokens#show'
    patch 'calculator_preferences', to: 'calculator_preferences#update'
    root 'about#home'

    get 'visits', to: 'public/visits#index', as: :public_visits
    get 'my/visits', to: 'visits#index', as: :private_visits
    get 'my/days', to: 'days#index', as: :private_days
    get 'my/visas', to: 'visas#index', as: :private_visas
    resources :visits, except: [:index] do
      collection do
        get 'for_date' # Get visits for a specific date
        get 'max_stay_info' # Get max stay info for entry date
      end
    end
    resources :visas, except: [:index, :show]
    get 'days', to: 'public/days#index', as: :days
    resources :people, except: :show do
      member do
        post :set_current
        post :make_primary
        patch :update_passport
        # Retire with the browser form transition in #360.
        patch 'update_nationality', action: :update_passport, as: nil
      end
    end
    
    get 'my_details' => 'users#edit'
    patch 'my_details' => 'users#update'
    delete 'my_details' => 'users#destroy', as: 'delete_account'
    get 'about' => 'about#about'
    get 'blog' => 'blogs#index', as: :blog_index
    get 'blog/:slug' => 'blogs#show', as: :blog
    get 'passport-lookup', to: 'about#lookup', as: :passport_lookup
    get 'about/answers/:code', to: 'about#answer', as: :passport_answer, format: false
    get 'about/:passport' => 'about#about', as: :passport_guide
    get 'disclaimer' => 'about#disclaimer'
    get 'privacy' => 'about#privacy'
    get 'datadeletion' => 'about#datadeletion'
    
    devise_for :users, skip: :omniauth_callbacks, controllers: {
      registrations: 'users/registrations',
      sessions: 'users/sessions',
      passwords: 'users/passwords'
    }

  end
  devise_for :users, only: :omniauth_callbacks, controllers: {omniauth_callbacks: 'users/omniauth_callbacks'}
end
