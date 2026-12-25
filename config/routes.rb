Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token
  namespace :notifications do
    resource :clearance, only: [ :create ]
  end
  resources :notifications, only: [ :index, :update ]
  resources :servers do
    resource :connection, only: [ :create, :destroy ]
    resources :channels, only: [ :create ]
    resources :messages, only: [ :create ]
    resources :conversations, only: [ :create ]
  end

  resources :channels, only: [ :show, :update, :destroy ] do
    resources :messages, only: [ :create, :index ]
    resources :uploads, only: [ :create ]
    resource :read, only: [ :create ], controller: "channel/reads"
  end

  resources :conversations, only: [ :show ] do
    resources :messages, only: [ :create, :index ], controller: "conversation/messages"
    resource :closure, only: [ :create ], controller: "conversation/closures"
    resource :read, only: [ :create ], controller: "conversation/reads"
  end

  resource :ison, only: [ :show ]
  resource :version, only: [ :show ]

  resources :api_tokens, only: [ :index, :new, :create, :destroy ]
  resource :mcp, only: [ :show, :create, :destroy ], controller: "mcp", format: false

  namespace :internal do
    namespace :irc do
      resources :connections, only: [ :create, :destroy ]
      resources :commands, only: [ :create ]
      resources :events, only: [ :create ]
      resource :status, only: [ :show ], controller: "status"
      resource :ison, only: [ :show ]
    end
  end

  post "rails/active_storage/direct_uploads", to: ->(_env) { [ 404, {}, [] ] }

  get "up" => "rails/health#show", as: :rails_health_check
  get "configurations/android_v1" => "configurations#android_v1"

  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "servers#index"
end
