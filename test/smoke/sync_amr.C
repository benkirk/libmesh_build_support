// sync_amr.C -- BoundaryInfo::sync() on a locally refined mesh.
//
// The reproducer FIN-S filed with pkgs/libmesh/patches/0001, kept as written
// except for one addition: before printing "sync OK" it checks the boundary mesh
// against counts taken independently from the interior mesh.  Not crashing is
// necessary but not sufficient -- the unpatched code also copied INTERIOR child
// sides into the boundary mesh, and a boundary mesh with extra elements in it
// would be wrong without aborting.  So:
//
//   - every active interior side with no neighbor is one active boundary-mesh
//     element, and nothing else is;
//   - the boundary mesh has as many refinement levels as the interior.
//
// Unpatched 1.7.9 and 1.8.4 abort in sync() (heap corruption in opt mode, the
// "which_child_am_i() was called with a non-child!" assert in dbg).
//
//   sync_amr          refine a 16x16 QUAD4 square twice along its boundary
//   sync_amr <mesh>   read a mesh instead (no refinement); counts still checked
#include "libmesh/libmesh.h"
#include "libmesh/replicated_mesh.h"
#include "libmesh/boundary_info.h"
#include "libmesh/mesh_tools.h"
#include "libmesh/mesh_generation.h"
#include "libmesh/mesh_refinement.h"
#include "libmesh/elem.h"
#include "libmesh/enum_elem_type.h"
#include <iostream>
#include <string>
using namespace libMesh;

int main (int argc, char ** argv)
{
  LibMeshInit init(argc, argv);
  ReplicatedMesh mesh(init.comm());
  if (argc > 1 && std::string(argv[1]) != "gen")
    mesh.read(argv[1]);
  else
    {
      MeshTools::Generation::build_square(mesh, 16, 16, 0., 1., 0., 1., QUAD4);
      MeshRefinement mr(mesh);
      for (int l = 0; l < 2; ++l)
        {
          for (auto & e : mesh.active_element_ptr_range())
            if (e->on_boundary()) e->set_refinement_flag(Elem::REFINE);
          mr.refine_elements();
        }
    }
  const unsigned int levels = MeshTools::n_levels(mesh);
  std::cout << "max level " << levels << std::endl;

  // Counted on the interior mesh, before sync() is involved.  The mesh is
  // replicated, so every rank sees every element and the count is global.
  dof_id_type want_active = 0;
  for (const auto & e : mesh.active_element_ptr_range())
    for (auto s : e->side_index_range())
      if (!e->neighbor_ptr(s))
        ++want_active;

  ReplicatedMesh bmesh(init.comm(), mesh.mesh_dimension()-1);
  mesh.get_boundary_info().sync(bmesh);
  bmesh.print_info();

  const dof_id_type got_active = bmesh.n_active_elem();
  const unsigned int got_levels = MeshTools::n_levels(bmesh);
  std::cout << "boundary mesh: " << got_active << " active elements (want "
            << want_active << "), " << got_levels << " levels (want "
            << levels << ")" << std::endl;
  if (got_active != want_active || got_levels != levels)
    {
      // libMesh silences cout on ranks other than 0; cerr is not silenced.
      if (init.comm().rank() == 0)
        std::cerr << "sync_amr: boundary mesh does not match the interior" << std::endl;
      return 1;
    }
  std::cout << "sync OK" << std::endl;
  return 0;
}
