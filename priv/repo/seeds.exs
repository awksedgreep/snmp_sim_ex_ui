# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     SnmpSimExUi.Repo.insert!(%SnmpSimExUi.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.

alias SnmpSimExUi.{Accounts, Repo}

# Create admin user if it doesn't exist
admin_email = "admin@snmpsim.local"

case Accounts.get_user_by_email(admin_email) do
  nil ->
    {:ok, admin_user} = Accounts.register_user(%{
      email: admin_email,
      password: "admin123456789"
    })
    
    IO.puts("Created admin user: #{admin_email}")
    IO.puts("Password: admin123456789")
    IO.puts("Note: You'll need to confirm the email via the confirmation link or manually confirm in the database.")
    IO.puts("Please change this password after first login!")
  
  _user ->
    IO.puts("Admin user already exists: #{admin_email}")
end
