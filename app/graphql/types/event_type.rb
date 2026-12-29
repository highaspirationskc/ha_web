# frozen_string_literal: true

module Types
  class EventType < Types::BaseObject
    field :id, ID, null: false
    field :name, String, null: false
    field :description, String, null: true
    field :event_date, GraphQL::Types::ISO8601DateTime, null: false
    field :location, String, null: true
    field :image_url, String, null: true
    def image_url
      object.image&.url
    end

    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :updated_at, GraphQL::Types::ISO8601DateTime, null: false

    field :event_type, Types::EventTypeType, null: false
    field :created_by, Types::UserType, null: false
    field :event_logs, [Types::EventLogType], null: false, description: "All logs for admins, otherwise only the current user's own"
    def event_logs
      admin? ? object.event_logs : object.event_logs.where(user: context[:current_user])
    end

    field :olympic_season, Types::OlympicSeasonType, null: true

    field :registered_users, [Types::UserType], null: false, description: "Users who registered for this event"
    def registered_users
      event_logs.registered.includes(:user).map(&:user)
    end

    field :arrived_users, [Types::UserType], null: false, description: "Users who checked in at this event"
    def arrived_users
      event_logs.arrived.includes(:user).map(&:user)
    end
  end
end
