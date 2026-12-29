# frozen_string_literal: true

module Types
  class BaseObject < GraphQL::Schema::Object
    edge_type_class(Types::BaseEdge)
    connection_type_class(Types::BaseConnection)
    field_class Types::BaseField

    private

    def admin?
      context[:current_user]&.admin? || false
    end

    # Personal data is only visible to admins and the person it belongs to.
    def admin_or_self?(user)
      admin? || (user.present? && user == context[:current_user])
    end
  end
end
