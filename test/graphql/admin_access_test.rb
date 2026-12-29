# frozen_string_literal: true

require "test_helper"

# The API must not expose other people's data, or let anyone but an admin
# manage program records.
class GraphQL::AdminAccessTest < ActiveSupport::TestCase
  NON_ADMIN_ROLES = %i[staff mentor mentee guardian volunteer].freeze

  def setup
    @admin = create_user(email: "admin@example.com")
    @mentor = create_mentor_user(email: "mentor@example.com")
    @team = Team.create!(name: "Blue Team", color: "#3B82F6")
    @mentee = create_mentee_user(email: "mentee@example.com", team: @team, mentor: @mentor.mentor)
    @other = create_mentee_user(email: "other@example.com", team: @team, mentor: @mentor.mentor)
    @other.update!(first_name: "Other", phone_number: "555-0100")
    @guardian = create_guardian_user(email: "guardian@example.com")
    @family_member = FamilyMember.create!(guardian: @guardian.guardian, mentee: @mentee.mentee, relationship_type: :parent)
    @users = {
      staff: create_staff_user(email: "staff@example.com"),
      mentor: @mentor,
      mentee: @mentee,
      guardian: @guardian,
      volunteer: create_volunteer_user(email: "volunteer@example.com")
    }

    @season = OlympicSeason.create!(name: "Winter", start_month: 12, start_day: 1, end_month: 2, end_day: 28)
    @event_type = EventType.create!(name: "Workshop", point_value: 10, category: :org)
    @event = Event.create!(name: "Kickoff", event_date: Time.current, event_type: @event_type, created_by: @admin)
    @other_log = EventLog.create!(event: @event, user: @other, log_type: :arrived)
    @own_log = EventLog.create!(event: @event, user: @mentee, log_type: :registered)
  end

  test "only admins can list or look up people, attendance and family links" do
    queries = [
      "{ users { id } }",
      "{ user(id: #{@other.id}) { id } }",
      "{ eventLogs { id } }",
      "{ eventLog(id: #{@other_log.id}) { id } }",
      "{ familyMembers { id } }",
      "{ familyMember(id: #{@family_member.id}) { id } }"
    ]

    queries.each do |query|
      NON_ADMIN_ROLES.each { |role| assert_admin_required query, role }

      result = execute(query, @admin)
      assert_nil result["errors"], query
      assert result["data"].values.first.present?, query
    end
  end

  test "only admins can change teams, events, event types, seasons and event logs" do
    destructive = {
      "deleteEventLog(id: #{@other_log.id}) { success }" => @other_log,
      "deleteEvent(id: #{@event.id}) { success }" => @event,
      "deleteEventType(id: #{@event_type.id}) { success }" => @event_type,
      "deleteOlympicSeason(id: #{@season.id}) { success }" => @season,
      "deleteTeam(id: #{@team.id}) { success }" => @team
    }
    mutations = [
      'createTeam(input: { name: "New", color: "#E11D48" }) { errors }',
      "updateTeam(input: { id: #{@team.id}, name: \"New\" }) { errors }",
      "createEvent(input: { name: \"New\", eventDate: \"2026-01-01\", eventTypeId: #{@event_type.id} }) { errors }",
      "updateEvent(input: { id: #{@event.id}, name: \"New\" }) { errors }",
      'createEventType(input: { name: "New", pointValue: 1, category: "org" }) { errors }',
      "updateEventType(input: { id: #{@event_type.id}, name: \"New\" }) { errors }",
      'createOlympicSeason(input: { name: "New", startMonth: 3, startDay: 1, endMonth: 4, endDay: 1 }) { errors }',
      "updateOlympicSeason(input: { id: #{@season.id}, name: \"New\" }) { errors }",
      "createEventLog(input: { eventId: #{@event.id}, userId: #{@mentee.id}, logType: \"arrived\" }) { errors }",
      "updateEventLog(input: { id: #{@own_log.id}, logType: \"arrived\" }) { errors }"
    ] + destructive.keys

    assert_no_difference -> { [Team, Event, EventType, OlympicSeason, EventLog].sum(&:count) } do
      mutations.each do |mutation|
        NON_ADMIN_ROLES.each { |role| assert_admin_required "mutation { #{mutation} }", role }
      end
    end
    assert_equal "Blue Team", @team.reload.name
    assert_equal "registered", @own_log.reload.log_type

    mutations.each { |mutation| assert_nil execute("mutation { #{mutation} }", @admin)["errors"], mutation }
  end

  test "nested rosters do not expose other people" do
    query = <<~GQL
      {
        teams {
          members { id } mentees { id } mentors { id } parents { id }
          eventLogs { user { id } }
        }
        events { eventLogs { user { id } } registeredUsers { id } arrivedUsers { id } }
      }
    GQL

    NON_ADMIN_ROLES.each do |role|
      data = execute(query, @users[role])["data"]
      ids = data.to_json.scan(/"id":"(\d+)"/).flatten.uniq
      assert_empty ids - [@users[role].id.to_s], "#{role} can see other people"
    end

    data = execute(query, @admin)["data"]
    assert_equal 4, data["teams"].first["members"].size
    assert_equal [@other.id.to_s], data["events"].first["arrivedUsers"].pluck("id")
  end

  test "users see their own event logs" do
    data = execute("{ currentUser { eventLogs { id } } events { registeredUsers { id } } }", @mentee)["data"]

    assert_equal [@own_log.id.to_s], data["currentUser"]["eventLogs"].pluck("id")
    assert_equal [@mentee.id.to_s], data["events"].first["registeredUsers"].pluck("id")
  end

  test "private fields on other users are hidden" do
    message = Message.create!(author: @other, subject: "Hi", message: "Hello", reply_mode: :reply_to_sender)
    MessageRecipient.create!(message: message, recipient: @mentor)
    query = <<~GQL
      { inbox { author {
        firstName email phoneNumber mentee { id } mentor { id } guardian { id } staff { id } volunteer { id }
        eventLogs { id } createdEvents { id }
      } } }
    GQL

    author = execute(query, @mentor).dig("data", "inbox", 0, "author")

    assert_equal "Other", author.delete("firstName")
    assert author.values.all?(&:blank?), author.inspect
  end

  test "a mentee cannot reach other mentees through their mentor or guardian" do
    query = <<~GQL
      { currentUser { mentee {
        mentor { user { email } mentees { id } }
        guardians { user { email } children { id } }
      } } }
    GQL

    mentee = execute(query, @mentee).dig("data", "currentUser", "mentee")

    assert_equal({ "user" => { "email" => nil }, "mentees" => [] }, mentee["mentor"])
    assert_equal [{ "user" => { "email" => nil }, "children" => [] }], mentee["guardians"]
  end

  test "mentors and guardians still see their own mentees" do
    mentor = execute("{ currentUser { email mentor { mentees { id totalPoints } } } }", @mentor)
    guardian = execute("{ currentUser { guardian { children { id gradeCards { id } } } } }", @guardian)

    assert_equal @mentor.email, mentor.dig("data", "currentUser", "email")
    assert_equal 2, mentor.dig("data", "currentUser", "mentor", "mentees").size
    assert_equal [@mentee.mentee.id.to_s], guardian.dig("data", "currentUser", "guardian", "children").pluck("id")
  end

  test "message recipients are limited to the viewer unless they wrote it" do
    message = Message.create!(author: @admin, subject: "News", message: "Hello", reply_mode: :no_replies)
    [@mentee, @other].each { |user| MessageRecipient.create!(message: message, recipient: user) }

    inbox = execute("{ inbox { recipients { id } } }", @mentee).dig("data", "inbox")
    sent = execute("{ sentMessages { recipients { id } } }", @admin).dig("data", "sentMessages")

    assert_equal [@mentee.id.to_s], inbox.first["recipients"].pluck("id")
    assert_equal 2, sent.first["recipients"].size
  end

  # The mobile app reads the email from this response.
  test "login returns the user's own email" do
    query = 'mutation { login(input: { email: "mentee@example.com", password: "Password123!" }) { token user { id email } } }'
    login = execute(query, nil).dig("data", "login")

    assert login["token"].present?
    assert_equal @mentee.email, login["user"]["email"]
  end

  private

  def execute(query, user)
    HaWebSchema.execute(query, context: { current_user: user })
  end

  def assert_admin_required(query, role)
    message = execute(query, @users[role]).dig("errors", 0, "message")
    assert_equal "Admin access required", message, "#{role}: #{query}"
  end
end
