# The visit information blocks of one location: add, edit, reorder and remove
# them. Every change returns to the location page's block list.
class Admin::VisitBlocksController < Admin::ApplicationController
  MOVE_ACTIONS = %i[move_up move_down].freeze

  load_and_authorize_resource :location
  load_and_authorize_resource :visit_block, through: :location, except: MOVE_ACTIONS
  # Reordering is an edit of the block, so it needs the same permission.
  load_resource :visit_block, through: :location, only: MOVE_ACTIONS
  before_action :authorize_move, only: MOVE_ACTIONS

  def new; end

  def edit; end

  def create
    if @visit_block.save
      redirect_to_blocks "Block '#{@visit_block.title}' was added."
    else
      render action: 'new'
    end
  end

  def update
    if @visit_block.update(visit_block_params)
      redirect_to_blocks "Block '#{@visit_block.title}' was updated."
    else
      render action: 'edit'
    end
  end

  def destroy
    if @visit_block.destroy
      redirect_to_blocks "Block '#{@visit_block.title}' was removed."
    else
      flash[:error] = @visit_block.errors.full_messages.to_sentence
      redirect_to blocks_path
    end
  end

  def move_up
    redirect_after_move(@visit_block.move_up!, 'up')
  end

  def move_down
    redirect_after_move(@visit_block.move_down!, 'down')
  end

  private

  # A block already first (or last) stays put; say so rather than claim a move.
  def redirect_after_move(moved, direction)
    if moved
      redirect_to_blocks "Block '#{@visit_block.title}' was moved #{direction}."
    else
      redirect_to_blocks "Block '#{@visit_block.title}' cannot move further #{direction}."
    end
  end

  def authorize_move
    authorize! :update, @visit_block
  end

  def blocks_path
    admin_location_path(@location, anchor: 'visit-blocks')
  end

  def redirect_to_blocks(notice)
    flash[:notice] = notice
    redirect_to blocks_path
  end

  # A block's kind is chosen once, when it is added.
  def visit_block_params
    permitted = [:title, :body, :status, :venue_scope, { venue_ids: [] }]
    permitted.unshift(:kind) if action_name == 'create'
    params.require(:visit_block).permit(*permitted)
  end
end
