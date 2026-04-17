Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#index"
  get  "/confirmation" => "home#confirmation", as: :confirmation
  resources :messages, only: [:create]
  resources :panels, only: [:show]
end
