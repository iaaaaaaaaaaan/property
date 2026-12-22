Rails.application.routes.draw do
  root "products#index"

  resource :session, only: %i[ new create ]
  resources :line_items, only: :create
  resources :orders, only: %i[ index show ] do
    member do
      patch :coupon
      post :pay
    end
  end
end
