# "Ask Robotalia": a conversation is the signed-in session plus one account.
class ChatExchangesController < ApplicationController
  before_action :set_account

  def show
    @exchanges = conversation.order(:id).to_a
    @in_flight = @exchanges.any? { !_1.finished? }
  end

  def create
    exchange = conversation.new(question: params.dig(:chat_exchange, :question))

    if conversation.in_flight.exists?
      redirect_to account_chat_path(@account), alert: "Wait for the answer to your last question first.", status: :see_other
    elsif exchange.save
      ChatAnswerJob.perform_later(exchange)
      redirect_to account_chat_path(@account), status: :see_other
    else
      redirect_to account_chat_path(@account), alert: "Your question #{exchange.errors.messages_for(:question).to_sentence}.", status: :see_other
    end
  rescue ActiveRecord::RecordNotUnique
    # A second question arrived at the same moment as the first.
    redirect_to account_chat_path(@account), alert: "Wait for the answer to your last question first.", status: :see_other
  end

  private
    def set_account
      @account = Account.visible_to(Current.user).find(params[:account_id])
    end

    def conversation
      ChatExchange.where(session: Current.session, account: @account)
    end
end
