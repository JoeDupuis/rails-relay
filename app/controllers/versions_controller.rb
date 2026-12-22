class VersionsController < ApplicationController
  def show
    render json: { version: helpers.app_version }
  end
end
