# frozen_string_literal: true

module Mutations
  # Base class for mutations that only admins may run.
  class AdminMutation < AuthenticatedMutation
    def ready?(**args)
      super

      raise GraphQL::ExecutionError, "Admin access required" unless current_user.admin?

      true
    end
  end
end
