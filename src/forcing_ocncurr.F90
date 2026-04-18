!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||
!
!  module forcing_ocncurr
!
!  Ocean current nudging module for POP2 in CESM1.2.2.
!
!  Nudges horizontal velocities (U, V) toward a prescribed climatology
!  within a target region (tropical western Pacific by default).
!  W is NOT forced — diagnosed from continuity.
!
!  Relaxation applied at each baroclinic time step after velocity update:
!    U_new -= c2dtu * mask(i,j) / tau * (U_new - U_clim(i,j))
!    V_new -= c2dtu * mask(i,j) / tau * (V_new - V_clim(i,j))
!
!  U_clim / V_clim are 2D (depth-uniform nudging target), in cm/s,
!  stored on the POP U-grid (gx1v6, 320x384).
!
!  Buffer zone: cosine smoothing over nudge_buffer_deg degrees at
!  all four edges of the target region.
!
!  Namelist ocn_curr_nudge_nml is read from a dedicated file
!  'ocn_curr_nudge_in' placed in the case run directory (CESM rundir).
!  This avoids interactions with POP2's build-namelist validation that
!  would otherwise reject unrecognized variables in user_nl_pop2.
!
!  Integration into baroclinic.F90 is documented in
!  patches/baroclinic.F90.patch; see docs/INSTALL.md for the install flow.
!
!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||

module forcing_ocncurr

  use kinds_mod,       only: r8, int_kind, log_kind
  use blocks,          only: nx_block, ny_block, block, get_block
  use domain,          only: nblocks_clinic, blocks_clinic
  use domain_size,     only: km
  use grid,            only: ULAT, ULON, KMU
  use prognostic,      only: UVEL, VVEL, newtime
  use time_management, only: c2dtu
  use io_types,        only: nml_in, nml_filename, stdout
  use communicate,     only: my_task, master_task
  use exit_mod,        only: sigAbort, exit_POP
  use constants,       only: pi, c0, c1, p5, radian

  implicit none
  private

  !--- public interface ---
  logical, public :: lcurr_nudge = .false.
  public :: ocncurr_nudge_init
  public :: ocncurr_nudge_uv

  !--- namelist parameters ---
  character(256) :: curr_nudge_file  = ''
  real(r8)       :: tau_nudge_days   = 30.0_r8
  real(r8)       :: nudge_lon_w      = 100.0_r8   ! deg E
  real(r8)       :: nudge_lon_e      = 160.0_r8   ! deg E
  real(r8)       :: nudge_lat_s      = -20.0_r8   ! deg N
  real(r8)       :: nudge_lat_n      =  15.0_r8   ! deg N
  real(r8)       :: nudge_buffer_deg =   5.0_r8

  namelist /ocn_curr_nudge_nml/ &
    lcurr_nudge, curr_nudge_file, tau_nudge_days, &
    nudge_lon_w, nudge_lon_e, nudge_lat_s, nudge_lat_n, nudge_buffer_deg

  !--- module-private data ---
  real(r8), allocatable :: UVEL_clim_blk(:,:,:)   ! (nx_block, ny_block, nblocks)
  real(r8), allocatable :: VVEL_clim_blk(:,:,:)
  real(r8), allocatable :: nudge_mask_blk(:,:,:)   ! 0..1 cosine-smoothed

  real(r8) :: tau_nudge_sec
  logical  :: initialized = .false.

contains

!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||
!  ocncurr_nudge_init
!
!  Read namelist, load U/V climatology from netCDF, build nudging mask.
!  Call once from baroclinic_init().
!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||

  subroutine ocncurr_nudge_init()

    use netcdf

    integer :: nml_error
    integer :: ncid, varid_u, varid_v
    integer :: nlon_file, nlat_file
    integer, dimension(2) :: dimids

    real(r8), allocatable :: uclim_global(:,:), vclim_global(:,:)

    integer :: iblock, i, j, iglobal, jglobal
    type(block) :: this_block
    real(r8) :: lon_deg, lat_deg, wlat, wlon, buf

    !--- read namelist from dedicated file (separate from pop2_in) ---
    ! The file 'ocn_curr_nudge_in' must be present in the RUNDIR.
    open(nml_in, file='ocn_curr_nudge_in', status='old', iostat=nml_error)
    if (nml_error /= 0) then
      if (my_task == master_task) &
        write(stdout,*) 'forcing_ocncurr: ocn_curr_nudge_in not found; nudging disabled'
      lcurr_nudge = .false.
    else
      read(nml_in, nml=ocn_curr_nudge_nml, iostat=nml_error)
      if (nml_error /= 0 .and. my_task == master_task) &
        write(stdout,*) 'forcing_ocncurr: ocn_curr_nudge_nml read error'
      close(nml_in)
    end if

    if (.not. lcurr_nudge) return

    if (my_task == master_task) then
      write(stdout,*) ''
      write(stdout,*) '=== Ocean current nudging ENABLED ==='
      write(stdout,*) '    file       : ', trim(curr_nudge_file)
      write(stdout,*) '    tau (days) : ', tau_nudge_days
      write(stdout,'(a,4f8.2)') '    lon/lat    : ', &
            nudge_lon_w, nudge_lon_e, nudge_lat_s, nudge_lat_n
      write(stdout,*) '    buffer deg : ', nudge_buffer_deg
    end if

    tau_nudge_sec = tau_nudge_days * 86400.0_r8

    !--- open and read netCDF climatology ---
    call check_nc(nf90_open(trim(curr_nudge_file), NF90_NOWRITE, ncid))
    call check_nc(nf90_inq_varid(ncid, 'UVEL_clim', varid_u))
    call check_nc(nf90_inq_varid(ncid, 'VVEL_clim', varid_v))
    call check_nc(nf90_inquire_variable(ncid, varid_u, dimids=dimids))
    call check_nc(nf90_inquire_dimension(ncid, dimids(1), len=nlon_file))
    call check_nc(nf90_inquire_dimension(ncid, dimids(2), len=nlat_file))

    allocate(uclim_global(nlon_file, nlat_file))
    allocate(vclim_global(nlon_file, nlat_file))
    call check_nc(nf90_get_var(ncid, varid_u, uclim_global))
    call check_nc(nf90_get_var(ncid, varid_v, vclim_global))
    call check_nc(nf90_close(ncid))

    !--- allocate and fill per-block arrays ---
    allocate(UVEL_clim_blk(nx_block, ny_block, nblocks_clinic))
    allocate(VVEL_clim_blk(nx_block, ny_block, nblocks_clinic))
    allocate(nudge_mask_blk(nx_block, ny_block, nblocks_clinic))
    UVEL_clim_blk = c0
    VVEL_clim_blk = c0
    nudge_mask_blk = c0

    buf = nudge_buffer_deg

    do iblock = 1, nblocks_clinic
      this_block = get_block(blocks_clinic(iblock), iblock)

      do j = 1, ny_block
        do i = 1, nx_block

          ! U-grid longitude (radians → degrees, normalize to [0,360))
          lon_deg = ULON(i,j,iblock) * radian
          lat_deg = ULAT(i,j,iblock) * radian
          if (lon_deg < 0.0_r8)    lon_deg = lon_deg + 360.0_r8
          if (lon_deg >= 360.0_r8) lon_deg = lon_deg - 360.0_r8

          ! map to climatology file (global index)
          iglobal = this_block%i_glob(i)
          jglobal = this_block%j_glob(j)

          if (iglobal >= 1 .and. iglobal <= nlon_file .and. &
              jglobal >= 1 .and. jglobal <= nlat_file) then
            UVEL_clim_blk(i,j,iblock) = uclim_global(iglobal, jglobal)
            VVEL_clim_blk(i,j,iblock) = vclim_global(iglobal, jglobal)
          end if

          ! latitude weight (cosine buffer)
          if (lat_deg < nudge_lat_s .or. lat_deg > nudge_lat_n) then
            wlat = c0
          else if (lat_deg <= nudge_lat_s + buf) then
            wlat = p5 * (c1 - cos(pi * (lat_deg - nudge_lat_s) / buf))
          else if (lat_deg >= nudge_lat_n - buf) then
            wlat = p5 * (c1 - cos(pi * (nudge_lat_n - lat_deg) / buf))
          else
            wlat = c1
          end if

          ! longitude weight (cosine buffer)
          if (lon_deg < nudge_lon_w .or. lon_deg > nudge_lon_e) then
            wlon = c0
          else if (lon_deg <= nudge_lon_w + buf) then
            wlon = p5 * (c1 - cos(pi * (lon_deg - nudge_lon_w) / buf))
          else if (lon_deg >= nudge_lon_e - buf) then
            wlon = p5 * (c1 - cos(pi * (nudge_lon_e - lon_deg) / buf))
          else
            wlon = c1
          end if

          nudge_mask_blk(i,j,iblock) = wlat * wlon

          ! no nudging on land
          if (KMU(i,j,iblock) == 0) nudge_mask_blk(i,j,iblock) = c0

        end do
      end do
    end do

    deallocate(uclim_global, vclim_global)
    initialized = .true.

    if (my_task == master_task) &
      write(stdout,*) 'forcing_ocncurr: initialization complete'

  end subroutine ocncurr_nudge_init

!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||
!  ocncurr_nudge_uv
!
!  Apply nudging to UVEL and VVEL at the current baroclinic step.
!  Called inside the second block loop in baroclinic_driver(), after
!  the depth-mean baroclinic velocity normalization, for each iblock.
!
!  Uses module-level prognostic arrays UVEL/VVEL and time variable newtime.
!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||

  subroutine ocncurr_nudge_uv(iblock)

    integer(int_kind), intent(in) :: iblock
    integer :: i, j, k
    real(r8) :: fac

    if (.not. initialized) return

    do j = 1, ny_block
      do i = 1, nx_block
        if (nudge_mask_blk(i,j,iblock) == c0) cycle

        ! relaxation coefficient: c2dtu * mask / tau  (dimensionless, <<1)
        fac = c2dtu * nudge_mask_blk(i,j,iblock) / tau_nudge_sec

        do k = 1, KMU(i,j,iblock)
          UVEL(i,j,k,newtime,iblock) = UVEL(i,j,k,newtime,iblock) &
            - fac * (UVEL(i,j,k,newtime,iblock) - UVEL_clim_blk(i,j,iblock))
          VVEL(i,j,k,newtime,iblock) = VVEL(i,j,k,newtime,iblock) &
            - fac * (VVEL(i,j,k,newtime,iblock) - VVEL_clim_blk(i,j,iblock))
        end do
      end do
    end do

  end subroutine ocncurr_nudge_uv

!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||
!  check_nc — abort on NetCDF error
!|||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||||

  subroutine check_nc(status)
    use netcdf
    integer, intent(in) :: status
    if (status /= NF90_NOERR) then
      call exit_POP(sigAbort, 'forcing_ocncurr: netCDF error: ' // &
                    trim(nf90_strerror(status)))
    end if
  end subroutine check_nc

end module forcing_ocncurr
