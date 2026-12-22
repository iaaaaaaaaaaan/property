class TransfersController < ApplicationController
  before_action :require_login

  def create
    source = current_user.accounts.find_by(id: params[:source_id])
    return head :forbidden unless source

    destination = Account.find_by(id: params[:destination_id])
    return head :not_found unless destination

    transfer = TransferFunds.call(source: source, destination: destination, amount: Integer(params[:amount], exception: false))
    render json: { id: transfer.id, amount: transfer.amount }, status: :created
  rescue TransferFunds::Rejected => error
    render json: { error: error.message }, status: :unprocessable_entity
  end
end
