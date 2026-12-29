# frozen_string_literal: true

require "test_helper"

class EventAttendanceTest < ActionDispatch::IntegrationTest
  setup do
    @staff = create_staff_user
    @mentee = create_mentee_user
    event_type = EventType.create!(name: "Workshop", point_value: 10, category: :org)
    @event = Event.create!(name: "Kickoff", event_date: Time.current, event_type: event_type, created_by: @staff)
  end

  test "the legacy attendance and registration pages are gone" do
    log_in @staff

    %w[/event_logs /event_logs/new /event_registrations /event_registrations/new].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "the kiosk page is public" do
    get kiosk_event_path(@event)

    assert_response :success
  end

  test "staff can check someone in from the kiosk" do
    log_in @staff

    assert_difference -> { @event.event_logs.arrived.count } => 1, -> { @mentee.mentee.point_logs.sum(:points) } => 10 do
      post kiosk_checkin_event_path(@event), params: { user_id: @mentee.id }, as: :json
    end
    assert response.parsed_body["success"]
  end

  test "a mentee cannot search or check in from the kiosk" do
    log_in @mentee

    get kiosk_search_event_path(@event, query: "a"), as: :json
    assert_response :unauthorized

    assert_no_difference -> { EventLog.count } do
      post kiosk_checkin_event_path(@event), params: { user_id: @mentee.id }, as: :json
    end
    assert_response :unauthorized
  end

  test "staff can add and remove attendance from a user's page" do
    log_in @staff

    assert_difference -> { @mentee.event_logs.count }, 1 do
      post add_event_log_user_path(@mentee), params: { event_id: @event.id, log_type: "arrived" }
    end
    assert_difference -> { @mentee.event_logs.count }, -1 do
      delete remove_event_log_user_path(@mentee, event_log_id: @mentee.event_logs.last.id)
    end
  end

  private

  def log_in(user)
    post login_path, params: { email: user.email, password: "Password123!" }
  end
end
