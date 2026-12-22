class DocumentsController < ApplicationController
  before_action :require_login

  def index
    render json: Document.visible_to(current_user).order(:id).map { |document| document_json(document) }
  end

  def show
    document = Document.find(params[:id])
    # 404 rather than 403, so that a stranger cannot tell which ids exist.
    return head :not_found unless document.visible_to?(current_user)

    render json: document_json(document)
  end

  def update
    document = Document.find(params[:id])
    return head :not_found unless document.visible_to?(current_user)
    return head :forbidden unless document.editable_by?(current_user)

    document.update!(params.expect(document: [ :title, :body, :confidential ]))
    render json: document_json(document)
  end

  private
    def document_json(document)
      { id: document.id, title: document.title, body: document.body, confidential: document.confidential }
    end
end
