defmodule FleetmsWeb.LayoutComponents do
  use Phoenix.Component
  import FleetmsWeb.CoreComponents, only: [button: 1]
  use FleetmsWeb, :verified_routes
  use Gettext, backend: FleetmsWeb.Gettext
  alias Fleetms.FeatureFlags

  @doc "Saudi Sicli brand: official logo file if present, elegant text fallback otherwise."
  attr :locale, :string, default: "ar"
  attr :class, :string, default: "h-12"
  attr :text_class, :string, default: "text-xl font-bold text-gray-900 dark:text-white"

  def company_brand(assigns) do
    assigns = assign(assigns, :logo?, Fleetms.Branding.logo_available?())

    ~H"""
    <span class="inline-flex items-center gap-3">
      <img
        :if={@logo?}
        src={Fleetms.Branding.logo_path()}
        class={@class}
        alt={Fleetms.Branding.company_name(@locale)}
      />
      <span
        :if={!@logo?}
        class="inline-flex items-center justify-center w-11 h-11 rounded-lg bg-red-600 text-white font-extrabold shrink-0"
        aria-hidden="true"
      >
        SS
      </span>
      <span :if={!@logo?} class={@text_class}>
        <%= Fleetms.Branding.company_name(@locale) %>
        <span class="block text-xs font-medium text-gray-500 dark:text-gray-400">
          <%= if @locale == "ar",
            do: Fleetms.Branding.company_name_en(),
            else: Fleetms.Branding.company_name_ar() %>
        </span>
      </span>
    </span>
    """
  end

  @doc "Arabic / English language switcher (full reload via LocaleController)."
  attr :locale, :string, default: "ar"

  def language_switcher(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1 text-sm font-medium" dir="ltr">
      <a
        href="/locale/ar"
        class={
          if @locale == "ar",
            do: "px-2 py-1 rounded bg-red-600 text-white",
            else:
              "px-2 py-1 rounded text-gray-700 dark:text-gray-200 hover:bg-gray-100 dark:hover:bg-gray-700"
        }
      >
        عربي
      </a>
      <a
        href="/locale/en"
        class={
          if @locale == "en",
            do: "px-2 py-1 rounded bg-red-600 text-white",
            else:
              "px-2 py-1 rounded text-gray-700 dark:text-gray-200 hover:bg-gray-100 dark:hover:bg-gray-700"
        }
      >
        English
      </a>
    </span>
    """
  end

  @doc "Developer credit (admin-editable via organization settings)."
  attr :locale, :string, default: "ar"
  attr :organization, :map, default: nil

  def developer_credit(assigns) do
    ~H"""
    <p class="text-sm text-center text-gray-500 dark:text-gray-400">
      <%= Fleetms.Branding.credit(@organization, @locale) %>
    </p>
    """
  end

  @doc """
  A Navbar component for public pages
  """

  attr :current_user, :map, required: true
  attr :locale, :string, default: "ar"

  def public_navbar(assigns) do
    ~H"""
    <header>
      <nav class="bg-white border-gray-200 px-4 lg:px-6 py-2.5 dark:bg-gray-800">
        <div class="flex flex-wrap justify-between items-center mx-auto max-w-screen-xl">
          <a href="/" class="flex items-center">
            <.company_brand locale={assigns[:locale] || "ar"} />
          </a>
          <div class="flex items-center lg:order-2">
            <.language_switcher locale={assigns[:locale] || "ar"} />
            <button
              id="themeToggle"
              data-tooltip-target="tooltip-toggle"
              type="button"
              class="text-gray-500 dark:text-gray-400 hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none focus:ring-4 focus:ring-gray-200 dark:focus:ring-gray-700 rounded-lg text-sm p-2.5 mr-2.5"
            >
              <svg
                id="themeToggleDarkIcon"
                class="hidden w-5 h-5"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path d="M17.293 13.293A8 8 0 016.707 2.707a8.001 8.001 0 1010.586 10.586z"></path>
              </svg>
              <svg
                id="themeToggleLightIcon"
                class="hidden w-5 h-5"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  d="M10 2a1 1 0 011 1v1a1 1 0 11-2 0V3a1 1 0 011-1zm4 8a4 4 0 11-8 0 4 4 0 018 0zm-.464 4.95l.707.707a1 1 0 001.414-1.414l-.707-.707a1 1 0 00-1.414 1.414zm2.12-10.607a1 1 0 010 1.414l-.706.707a1 1 0 11-1.414-1.414l.707-.707a1 1 0 011.414 0zM17 11a1 1 0 100-2h-1a1 1 0 100 2h1zm-7 4a1 1 0 011 1v1a1 1 0 11-2 0v-1a1 1 0 011-1zM5.05 6.464A1 1 0 106.465 5.05l-.708-.707a1 1 0 00-1.414 1.414l.707.707zm1.414 8.486l-.707.707a1 1 0 01-1.414-1.414l.707-.707a1 1 0 011.414 1.414zM4 11a1 1 0 100-2H3a1 1 0 000 2h1z"
                  fill-rule="evenodd"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>
            <div
              id="tooltip-toggle"
              role="tooltip"
              class="absolute z-10 invisible inline-block px-3 py-2 text-sm font-medium text-white transition-opacity duration-300 bg-gray-900 rounded-lg shadow-sm opacity-0 tooltip"
            >
              Toggle dark mode
              <div class="tooltip-arrow" data-popper-arrow></div>
            </div>

            <%= if @current_user do %>
              <.link navigate={~p"/dashboard"}>
                <.button>
                  Dashboard
                </.button>
              </.link>
              <button
                class="flex items-center gap-4 hover:cursor-pointer hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none focus:ring-4 focus:ring-gray-200 dark:focus:ring-gray-700 rounded-lg p-2 mr-2.5"
                id="user-menu-button"
                aria-expanded="false"
                data-dropdown-toggle="dropdown"
              >
                <img
                  class="w-10 h-10 rounded-full"
                  src={
                    Fleetms.UserProfilePhoto.url(
                      {@current_user.user_profile.profile_photo, @current_user.user_profile},
                      :thumb
                    )
                  }
                  alt={"#{@current_user.full_name} Profile Photo"}
                />
                <div class="font-medium dark:text-white">
                  <div><%= @current_user.full_name %></div>
                  <div class="text-sm text-gray-500 dark:text-gray-400">
                    <%= @current_user.email %>
                  </div>
                </div>
              </button>
              <!-- Dropdown menu -->
              <div
                class="hidden z-50 my-4 w-56 text-base list-none bg-white rounded divide-y divide-gray-100 shadow dark:bg-gray-700 dark:divide-gray-600"
                id="dropdown"
              >
                <ul class="py-1 text-gray-500 dark:text-gray-400" aria-labelledby="dropdown">
                  <li>
                    <.link
                      navigate={~p"/my_profile"}
                      class="block py-2 px-4 text-sm hover:bg-gray-100 dark:hover:bg-gray-600 dark:text-gray-400 dark:hover:text-white"
                    >
                      <%= gettext("My profile") %>
                    </.link>
                  </li>
                  <li>
                    <.link
                      navigate={~p"/settings"}
                      class="block py-2 px-4 text-sm hover:bg-gray-100 dark:hover:bg-gray-600 dark:text-gray-400 dark:hover:text-white"
                    >
                      <%= gettext("Account settings") %>
                    </.link>
                  </li>
                </ul>
                <ul class="py-1 text-gray-500 dark:text-gray-400" aria-labelledby="dropdown">
                  <li>
                    <.link
                      navigate={~p"/sign-out"}
                      class="block py-2 px-4 text-sm hover:bg-gray-100 dark:hover:bg-gray-600 dark:hover:text-white"
                    >
                      <%= gettext("Sign out") %>
                    </.link>
                  </li>
                </ul>
              </div>
            <% else %>
              <.link navigate={~p"/demo/sign-in"}>
                <.button>
                  <%= gettext("Demo") %>
                </.button>
              </.link>
              <.link navigate={~p"/sign-in"}>
                <.button kind={:light}>
                  <%= gettext("Sign In") %>
                </.button>
              </.link>
              <.link :if={FeatureFlags.Accounts.user_registration_enabled?()} navigate={~p"/sign-up"}>
                <.button>
                  <%= gettext("Sign up") %>
                </.button>
              </.link>
            <% end %>
            <button
              data-collapse-toggle="mobile-menu-2"
              type="button"
              class="inline-flex items-center p-2 ml-1 text-sm text-gray-500 rounded-lg lg:hidden hover:bg-gray-100 focus:outline-none focus:ring-2 focus:ring-gray-200 dark:text-gray-400 dark:hover:bg-gray-700 dark:focus:ring-gray-600"
              aria-controls="mobile-menu-2"
              aria-expanded="false"
            >
              <span class="sr-only"><%= gettext("Open main menu") %></span>
              <svg
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M3 5a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1zM3 10a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1zM3 15a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
              <svg
                class="hidden w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M4.293 4.293a1 1 0 011.414 0L10 8.586l4.293-4.293a1 1 0 111.414 1.414L11.414 10l4.293 4.293a1 1 0 01-1.414 1.414L10 11.414l-4.293 4.293a1 1 0 01-1.414-1.414L8.586 10 4.293 5.707a1 1 0 010-1.414z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>
          </div>
          <div
            class="hidden justify-between items-center w-full lg:flex lg:w-auto lg:order-1"
            id="mobile-menu-2"
          >
            <ul class="flex flex-col mt-4 font-medium lg:flex-row lg:space-x-8 lg:mt-0">
              <li>
                <a
                  href="/notifications"
                  class="block py-2 pr-4 pl-3 text-primary-600 border-b border-gray-100 hover:bg-gray-50 lg:hover:bg-transparent lg:border-0 lg:hover:text-primary-700 lg:p-0 dark:text-primary-500 lg:dark:hover:text-white dark:hover:bg-gray-700 dark:hover:text-white lg:dark:hover:bg-transparent dark:border-gray-700"
                  aria-current="page"
                >
                  Home
                </a>
              </li>
              <li>
                <a
                  href="/about"
                  class="block py-2 pr-4 pl-3 text-gray-700 border-b border-gray-100 hover:bg-gray-50 lg:hover:bg-transparent lg:border-0 lg:hover:text-primary-700 lg:p-0 dark:text-gray-400 lg:dark:hover:text-white dark:hover:bg-gray-700 dark:hover:text-white lg:dark:hover:bg-transparent dark:border-gray-700"
                >
                  Features
                </a>
              </li>
              <li>
                <a
                  href="/about"
                  class="block py-2 pr-4 pl-3 text-gray-700 border-b border-gray-100 hover:bg-gray-50 lg:hover:bg-transparent lg:border-0 lg:hover:text-primary-700 lg:p-0 dark:text-gray-400 lg:dark:hover:text-white dark:hover:bg-gray-700 dark:hover:text-white lg:dark:hover:bg-transparent dark:border-gray-700"
                >
                  Contact
                </a>
              </li>
              <li>
                <a
                  href="/about"
                  class="block py-2 pr-4 pl-3 text-gray-700 border-b border-gray-100 hover:bg-gray-50 lg:hover:bg-transparent lg:border-0 lg:hover:text-primary-700 lg:p-0 dark:text-gray-400 lg:dark:hover:text-white dark:hover:bg-gray-700 dark:hover:text-white lg:dark:hover:bg-transparent dark:border-gray-700"
                >
                  Blog
                </a>
              </li>
            </ul>
          </div>
        </div>
      </nav>
    </header>
    """
  end

  attr :current_user, :map, required: false
  attr :locale, :string, default: "ar"

  def navbar(assigns) do
    ~H"""
    <nav
      id="navbar"
      phx-hook="initDarkModeToggle"
      class="fixed z-30 w-full bg-white border-b border-gray-200 dark:bg-gray-800 dark:border-gray-700"
    >
      <div class="py-3 px-3 lg:px-5 lg:pl-3">
        <div class="flex justify-between items-center gap-1 sm:gap-2 min-w-0">
          <div class="flex justify-start items-center min-w-0">
            <button
              id="toggleSidebar"
              aria-expanded="true"
              aria-controls="sidebar"
              class="hidden p-2 mr-3 text-gray-600 rounded cursor-pointer lg:inline hover:text-gray-900 hover:bg-gray-100 dark:text-gray-400 dark:hover:text-white dark:hover:bg-gray-700"
            >
              <svg
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M3 5a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1zM3 10a1 1 0 011-1h6a1 1 0 110 2H4a1 1 0 01-1-1zM3 15a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>
            <button
              id="toggleSidebarMobile"
              aria-expanded="true"
              aria-controls="sidebar"
              class="p-2 mr-2 text-gray-600 rounded cursor-pointer lg:hidden hover:text-gray-900 hover:bg-gray-100 focus:bg-gray-100 dark:focus:bg-gray-700 focus:ring-2 focus:ring-gray-100 dark:focus:ring-gray-700 dark:text-gray-400 dark:hover:bg-gray-700 dark:hover:text-white"
            >
              <svg
                id="toggleSidebarMobileHamburger"
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M3 5a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1zM3 10a1 1 0 011-1h6a1 1 0 110 2H4a1 1 0 01-1-1zM3 15a1 1 0 011-1h12a1 1 0 110 2H4a1 1 0 01-1-1z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
              <svg
                id="toggleSidebarMobileClose"
                class="hidden w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M4.293 4.293a1 1 0 011.414 0L10 8.586l4.293-4.293a1 1 0 111.414 1.414L11.414 10l4.293 4.293a1 1 0 01-1.414 1.414L10 11.414l-4.293 4.293a1 1 0 01-1.414-1.414L8.586 10 4.293 5.707a1 1 0 010-1.414z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>
            <.link href={~p"/dashboard"} class="flex shrink-0">
              <.company_brand locale={assigns[:locale] || "ar"} class="h-10" />
            </.link>
            <.language_switcher locale={assigns[:locale] || "ar"} />
            <form action="/fleet-vehicles" method="GET" class="hidden lg:block lg:pl-2 min-w-0">
              <label for="topbar-search" class="sr-only"><%= gettext("Search") %></label>
              <div class="relative mt-1 lg:w-64 2xl:w-96">
                <div class="flex absolute inset-y-0 left-0 items-center pl-3 pointer-events-none">
                  <svg
                    class="w-5 h-5 text-gray-500 dark:text-gray-400"
                    fill="currentColor"
                    viewBox="0 0 20 20"
                    xmlns="http://www.w3.org/2000/svg"
                  >
                    <path
                      fill-rule="evenodd"
                      d="M8 4a4 4 0 100 8 4 4 0 000-8zM2 8a6 6 0 1110.89 3.476l4.817 4.817a1 1 0 01-1.414 1.414l-4.816-4.816A6 6 0 012 8z"
                      clip-rule="evenodd"
                    >
                    </path>
                  </svg>
                </div>
                <input
                  type="text"
                  name="q"
                  id="topbar-search"
                  class="bg-gray-50 border border-gray-300 text-gray-900 sm:text-sm rounded-lg focus:ring-primary-500 focus:border-primary-500 block w-full pl-10 p-2.5 dark:bg-gray-700 dark:border-gray-600 dark:placeholder-gray-400 dark:text-white dark:focus:ring-primary-500 dark:focus:border-primary-500"
                  placeholder={gettext("Search")}
                />
              </div>
            </form>
          </div>
          <div class="flex items-center shrink-0">
            <button
              id="toggleSidebarMobileSearch"
              type="button"
              class="p-2 text-gray-500 rounded-lg lg:hidden hover:text-gray-900 hover:bg-gray-100 dark:text-gray-400 dark:hover:bg-gray-700 dark:hover:text-white"
            >
              <span class="sr-only"><%= gettext("Search") %></span>

              <svg
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  fill-rule="evenodd"
                  d="M8 4a4 4 0 100 8 4 4 0 000-8zM2 8a6 6 0 1110.89 3.476l4.817 4.817a1 1 0 01-1.414 1.414l-4.816-4.816A6 6 0 012 8z"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>

            <.link
              navigate={~p"/notifications"}
              class="relative p-2 text-gray-500 rounded-lg hover:text-gray-900 hover:bg-gray-100 dark:text-gray-400 dark:hover:text-white dark:hover:bg-gray-700"
            >
              <span class="sr-only"><%= gettext("View notifications") %></span>
              <svg
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path d="M10 2a6 6 0 00-6 6v3.586l-.707.707A1 1 0 004 14h12a1 1 0 00.707-1.707L16 11.586V8a6 6 0 00-6-6zM10 18a3 3 0 01-3-3h6a3 3 0 01-3 3z">
                </path>
              </svg>
              <%= if unread_notifications(@current_user) > 0 do %>
                <span class="absolute -top-1 -end-1 bg-red-600 text-white text-xs rounded-full px-1.5">
                  <%= unread_notifications(@current_user) %>
                </span>
              <% end %>
            </.link>
            <button
              type="button"
              hidden
              data-dropdown-toggle="notification-dropdown"
              class="p-2 text-gray-500 rounded-lg hover:text-gray-900 hover:bg-gray-100 dark:text-gray-400 dark:hover:text-white dark:hover:bg-gray-700"
            >
              <span class="sr-only"><%= gettext("View notifications") %></span>

              <svg
                class="w-6 h-6"
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path d="M10 2a6 6 0 00-6 6v3.586l-.707.707A1 1 0 004 14h12a1 1 0 00.707-1.707L16 11.586V8a6 6 0 00-6-6zM10 18a3 3 0 01-3-3h6a3 3 0 01-3 3z">
                </path>
              </svg>
            </button>

            <div
              class="hidden overflow-hidden z-20 z-50 my-4 max-w-sm text-base list-none bg-white rounded divide-y divide-gray-100 shadow-lg dark:divide-gray-600 dark:bg-gray-700"
              id="notification-dropdown"
            >
              <div class="block py-2 px-4 text-base font-medium text-center text-gray-700 bg-gray-50 dark:bg-gray-700 dark:text-gray-400">
                Notifications
              </div>

              <a
                href="/about"
                class="block py-2 text-base font-normal text-center text-gray-900 bg-gray-50 hover:bg-gray-100 dark:bg-gray-700 dark:text-white dark:hover:underline"
              >
                <div class="inline-flex items-center ">
                  <svg
                    class="mr-2 w-5 h-5"
                    fill="currentColor"
                    viewBox="0 0 20 20"
                    xmlns="http://www.w3.org/2000/svg"
                  >
                    <path d="M10 12a2 2 0 100-4 2 2 0 000 4z"></path>
                    <path
                      fill-rule="evenodd"
                      d="M.458 10C1.732 5.943 5.522 3 10 3s8.268 2.943 9.542 7c-1.274 4.057-5.064 7-9.542 7S1.732 14.057.458 10zM14 10a4 4 0 11-8 0 4 4 0 018 0z"
                      clip-rule="evenodd"
                    >
                    </path>
                  </svg>
                  View all
                </div>
              </a>
            </div>

            <button
              id="theme-toggle"
              data-tooltip-target="tooltip-toggle"
              type="button"
              class="text-gray-500 dark:text-gray-400 hover:bg-gray-100 dark:hover:bg-gray-700 focus:outline-none focus:ring-4 focus:ring-gray-200 dark:focus:ring-gray-700 rounded-lg text-sm p-2.5"
            >
              <svg
                id="theme-toggle-dark-icon"
                class="hidden w-5 h-5"
                data-clone-attributes
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path d="M17.293 13.293A8 8 0 016.707 2.707a8.001 8.001 0 1010.586 10.586z"></path>
              </svg>
              <svg
                id="theme-toggle-light-icon"
                class="hidden w-5 h-5"
                data-clone-attributes
                fill="currentColor"
                viewBox="0 0 20 20"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  d="M10 2a1 1 0 011 1v1a1 1 0 11-2 0V3a1 1 0 011-1zm4 8a4 4 0 11-8 0 4 4 0 018 0zm-.464 4.95l.707.707a1 1 0 001.414-1.414l-.707-.707a1 1 0 00-1.414 1.414zm2.12-10.607a1 1 0 010 1.414l-.706.707a1 1 0 11-1.414-1.414l.707-.707a1 1 0 011.414 0zM17 11a1 1 0 100-2h-1a1 1 0 100 2h1zm-7 4a1 1 0 011 1v1a1 1 0 11-2 0v-1a1 1 0 011-1zM5.05 6.464A1 1 0 106.465 5.05l-.708-.707a1 1 0 00-1.414 1.414l.707.707zm1.414 8.486l-.707.707a1 1 0 01-1.414-1.414l.707-.707a1 1 0 011.414 1.414zM4 11a1 1 0 100-2H3a1 1 0 000 2h1z"
                  fill-rule="evenodd"
                  clip-rule="evenodd"
                >
                </path>
              </svg>
            </button>
            <div
              id="tooltip-toggle"
              role="tooltip"
              class="inline-block absolute invisible z-10 py-2 px-3 text-sm font-medium text-white bg-gray-900 rounded-lg shadow-sm opacity-0 transition-opacity duration-300 tooltip"
            >
              Toggle dark mode
              <div class="tooltip-arrow" data-popper-arrow></div>
            </div>

            <div class="flex items-center ml-3 relative">
              <div>
                <button
                  type="button"
                  class="flex text-sm bg-gray-800 rounded-full focus:ring-4 focus:ring-gray-300 dark:focus:ring-gray-600"
                  id="user-menu-button-2"
                  aria-expanded="false"
                  
                >
                  <span class="sr-only"><%= gettext("Open user menu") %></span>
                  <img
                    class="w-8 h-8 rounded-full"
                    src={
                      Fleetms.UserProfilePhoto.url(
                        {@current_user.user_profile.profile_photo, @current_user.user_profile},
                        :thumb
                      )
                    }
                    alt={"#{@current_user.full_name} Profile Photo"}
                  />
                </button>
              </div>

              <div
                class="hidden absolute end-0 top-full mt-2 w-56 z-50 text-base list-none bg-white rounded divide-y divide-gray-100 shadow dark:bg-gray-700 dark:divide-gray-600"
                id="dropdown-2"
              >
                <div class="py-3 px-4" role="none">
                  <p class="text-sm text-gray-900 dark:text-white" role="none">
                    <%= @current_user.full_name %>
                  </p>
                  <p class="text-sm font-medium text-gray-900 truncate dark:text-gray-300" role="none">
                    <%= @current_user.email %>
                  </p>
                </div>
                <ul class="py-1" role="none">
                  <li>
                    <.link
                      navigate={~p"/my_profile"}
                      class="block py-2 px-4 text-sm text-gray-700 hover:bg-gray-100 dark:text-gray-300 dark:hover:bg-gray-600 dark:hover:text-white"
                      role="menuitem"
                    >
                      My Profile
                    </.link>
                  </li>
                  <li>
                    <.link
                      navigate={~p"/settings"}
                      class="block py-2 px-4 text-sm text-gray-700 hover:bg-gray-100 dark:text-gray-300 dark:hover:bg-gray-600 dark:hover:text-white"
                      role="menuitem"
                    >
                      Settings
                    </.link>
                  </li>
                  <li>
                    <.link
                      navigate={~p"/sign-out"}
                      class="block py-2 px-4 text-sm text-gray-700 hover:bg-gray-100 dark:text-gray-300 dark:hover:bg-gray-600 dark:hover:text-white"
                      role="menuitem"
                    >
                      <%= gettext("Sign out") %>
                    </.link>
                  </li>
                </ul>
              </div>
            </div>
          </div>
        </div>
      </div>
    </nav>
    """
  end

  defp unread_notifications(nil), do: 0

  defp unread_notifications(user) do
    tenant = "fleetms_org_#{user.organization_id}"
    Fleetms.Notifications.unread_count(tenant, user)
  rescue
    _ -> 0
  end

  attr :active_link, :any, required: true
  attr :current_user, :map, required: true
  attr :locale, :string, default: "ar"

  def sidebar(assigns) do
    ~H"""
    <aside
      id="sidebar"
      phx-hook="initSidebarJs"
      class="flex hidden fixed top-0 start-0 z-20 flex-col flex-shrink-0 pt-16 w-64 h-full duration-75 lg:flex transition-width"
      aria-label="Sidebar"
    >
      <div class="flex relative flex-col flex-1 pt-0 min-h-0 bg-white border-e border-gray-200 dark:bg-gray-800 dark:border-gray-700">
        <div class="flex overflow-y-auto flex-col flex-1 pt-5 pb-4">
          <div class="flex-1 px-3 space-y-1 bg-white divide-y divide-gray-200 dark:bg-gray-800 dark:divide-gray-700">
            <ul class="pb-2 space-y-2">
              <li>
                <form action="/fleet-vehicles" method="GET" class="lg:hidden">
                  <label for="mobile-search" class="sr-only"><%= gettext("Search") %></label>
                  <div class="relative">
                    <div class="flex absolute inset-y-0 left-0 items-center pl-3 pointer-events-none">
                      <svg
                        class="w-5 h-5 text-gray-500"
                        fill="currentColor"
                        viewBox="0 0 20 20"
                        xmlns="http://www.w3.org/2000/svg"
                      >
                        <path
                          fill-rule="evenodd"
                          d="M8 4a4 4 0 100 8 4 4 0 000-8zM2 8a6 6 0 1110.89 3.476l4.817 4.817a1 1 0 01-1.414 1.414l-4.816-4.816A6 6 0 012 8z"
                          clip-rule="evenodd"
                        >
                        </path>
                      </svg>
                    </div>
                    <input
                      type="text"
                      name="q"
                      id="mobile-search"
                      class="bg-gray-50 border border-gray-300 text-gray-900 text-sm rounded-lg focus:ring-primary-500 focus:border-primary-500 block w-full pl-10 p-2.5 dark:bg-gray-700 dark:border-gray-600 dark:placeholder-gray-400 dark:text-gray-200 dark:focus:ring-primary-500 dark:focus:border-primary-500"
                      placeholder={gettext("Search")}
                    />
                  </div>
                </form>
              </li>
              <li>
                <.link
                  navigate={~p"/dashboard"}
                  class={[
                    "flex items-center px-2 text-base font-normal rounded-lg transition duration-75 group",
                    @active_link != :dashboard &&
                      "text-gray-900 dark:text-gray-200 hover:text-primary-600 dark:hover:text-primary-300 hover:bg-primary-50 dark:hover:bg-gray-700",
                    @active_link == :dashboard &&
                      "text-primary-600 dark:text-primary-300 bg-primary-50 dark:bg-gray-700"
                  ]}
                >
                  <i class="fa-solid fa-chart-pie w-6 h-8 text-xl text-gray-500 transition duration-75 group-hover:text-gray-900 dark:text-gray-400 dark:group-hover:text-white">
                  </i>
                  <span class="ms-3" sidebar-toggle-item><%= gettext("Dashboard") %></span>
                </.link>
              </li>
              <%= for {path, label, icon} <- [
                {"/fleet-vehicles", gettext("Vehicle Register"), "fa-car"},
                {"/fire-trucks", gettext("Fire Trucks"), "fa-fire-extinguisher"},
                {"/drivers", gettext("Drivers"), "fa-id-card"},
                {"/projects", gettext("Projects"), "fa-diagram-project"},
                {"/cities", gettext("Cities"), "fa-city"},
                {"/breakdowns", gettext("Breakdown Reports"), "fa-triangle-exclamation"},
                {"/workshops", gettext("Workshops"), "fa-screwdriver-wrench"},
                {"/invoices", gettext("Invoices"), "fa-file-invoice-dollar"},
                {"/sicli-reports", gettext("Reports"), "fa-file-lines"},
                {"/users", gettext("Users"), "fa-users"},
                {"/notifications", gettext("Notifications"), "fa-bell"},
                {"/notification-settings", gettext("Notification Settings"), "fa-gear"},
                {"/audit-log", gettext("Audit Log"), "fa-list-check"}
              ] do %>
                <li>
                  <.link
                    navigate={path}
                    class="flex items-center px-2 text-base font-normal rounded-lg text-gray-900 dark:text-gray-200 hover:text-red-600 hover:bg-red-50 dark:hover:bg-gray-700"
                  >
                    <i class={"fa-solid #{icon} w-6 h-8 text-xl text-gray-500 dark:text-gray-400"}>
                    </i>
                    <span class="ms-3" sidebar-toggle-item><%= label %></span>
                  </.link>
                </li>
              <% end %>
            </ul>
          </div>
        </div>
        <div
          class="hidden absolute bottom-0 left-0 justify-center p-4 space-x-4 w-full lg:flex"
          sidebar-bottom-menu
        >
          <div
            id="tooltip-settings"
            role="tooltip"
            class="inline-block absolute invisible z-10 py-2 px-3 text-sm font-medium text-white bg-gray-900 rounded-lg shadow-sm opacity-0 transition-opacity duration-300 tooltip dark:bg-gray-700"
          >
            Settings page
            <div class="tooltip-arrow" data-popper-arrow></div>
          </div>
        </div>
      </div>
    </aside>

    <div class="hidden fixed inset-0 z-10 bg-gray-900/50 dark:bg-gray-900/90" id="sidebarBackdrop">
    </div>
    """
  end

  attr :current_user, :map, default: nil
  attr :locale, :string, default: "ar"

  def footer(assigns) do
    ~H"""
    <footer class="p-4 my-6 mx-4 bg-white rounded-lg shadow md:flex md:items-center md:justify-between md:p-6 xl:p-8 dark:bg-gray-800">
      <ul class="flex flex-wrap items-center mb-6 space-y-1 md:mb-0">
        <li>
          <a
            href="/about"
            class="mr-4 text-sm font-normal text-gray-500 hover:underline md:mr-6 dark:text-gray-400"
          >
            Terms
            and conditions
          </a>
        </li>
        <li>
          <a
            href="/about"
            class="mr-4 text-sm font-normal text-gray-500 hover:underline md:mr-6 dark:text-gray-400"
          >
            Privacy
            Policy
          </a>
        </li>
        <li>
          <a
            href="/about"
            class="mr-4 text-sm font-normal text-gray-500 hover:underline md:mr-6 dark:text-gray-400"
          >
            Licensing
          </a>
        </li>
        <li>
          <a
            href="/about"
            class="mr-4 text-sm font-normal text-gray-500 hover:underline md:mr-6 dark:text-gray-400"
          >
            Cookie
            Policy
          </a>
        </li>
        <li>
          <a href="/about" class="text-sm font-normal text-gray-500 hover:underline dark:text-gray-400">
            Contact
          </a>
        </li>
      </ul>
    </footer>
    <p class="mt-10 text-sm text-center text-gray-500">
      &copy; <%= Fleetms.Branding.company_name(assigns[:locale] || "ar") %>
    </p>
    <.developer_credit
      locale={assigns[:locale] || "ar"}
      organization={assigns[:current_user] && assigns.current_user.organization}
    />
    <p class="mb-10 text-center">
      <a href="/about" class="text-sm text-primary-700 hover:underline"><%= gettext("About") %></a>
    </p>
    """
  end
end
