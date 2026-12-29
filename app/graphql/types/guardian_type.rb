# frozen_string_literal: true

module Types
  class GuardianType < Types::BaseObject
    field :id, ID, null: false
    field :user, Types::UserType, null: false
    field :children, [Types::MenteeType], null: false
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :updated_at, GraphQL::Types::ISO8601DateTime, null: false

    def children
      admin_or_self?(object.user) ? object.children : []
    end
  end
end
