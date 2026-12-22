Rails.application.routes.draw do
  resource :session, only: :create
  resources :boards, param: :slug, only: %i[ show update ] do
    patch :move, on: :member
    resources :cards, only: %i[ index create ]
  end
  get "stats", to: "boards#stats"
  get "menu", to: "boards#menu"
  get "front", to: "fronts#show"
  get "plain", to: "boards#plain"
end
